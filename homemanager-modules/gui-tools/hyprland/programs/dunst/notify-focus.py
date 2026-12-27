"""Focus the window that sent a notification when the notification is clicked.

dunst cannot hand apps an xdg-activation token, so Wayland apps often cannot
raise themselves when their "default" action is invoked. This daemon watches
the session bus instead: it records which process sent each notification and,
when the user clicks it, focuses that process's window (or the terminal and
tmux pane a command-line tool ran in) through hyprctl.
"""

import argparse
import json
import os
from pathlib import Path
import subprocess
import time

NOTIFICATIONS = "org.freedesktop.Notifications"
REASON_DISMISSED_BY_USER = 2
# dunst runs close_all as a burst of closes; wait this long to see the whole burst.
SETTLE_SECONDS = 0.15
# A middle/right click (dismiss) touched the marker file within this window.
DISMISS_CLICK_SECONDS = 1.0
MAX_TRACKED = 256


def ancestry(pid, proc=Path("/proc")):
    """Return pid followed by its parent chain, stopping before init."""
    chain = []
    while pid and pid > 1 and pid not in chain:
        chain.append(pid)
        try:
            stat = (proc / str(pid) / "stat").read_text()
        except OSError:
            break
        # The command name is parenthesised and may contain spaces.
        fields = stat[stat.rindex(")") + 2 :].split()
        pid = int(fields[1])
    return chain


def process_name(pid, proc=Path("/proc")):
    try:
        return (proc / str(pid) / "comm").read_text().strip()
    except OSError:
        return ""


def tmux_location(pid, chain, proc=Path("/proc")):
    """Return (socket, pane) when the sender ran inside tmux."""
    if not any(process_name(p, proc).startswith("tmux") for p in chain):
        return None
    try:
        raw = (proc / str(pid) / "environ").read_bytes()
    except OSError:
        return None
    env = dict(e.split("=", 1) for e in raw.decode(errors="replace").split("\0") if "=" in e)
    socket = env.get("TMUX", "").split(",")[0]
    pane = env.get("TMUX_PANE")
    return (socket, pane) if socket and pane else None


def most_recent(windows):
    return min(windows, key=lambda w: w.get("focusHistoryID", 1 << 30), default=None)


def window_for_pids(clients, pids):
    for pid in pids:
        match = most_recent([c for c in clients if c.get("pid") == pid])
        if match:
            return match
    return None


def window_for_names(clients, names):
    wanted = {n.lower() for n in names if n}
    wanted |= {n.rsplit(".", 1)[-1] for n in wanted}
    return most_recent(
        [
            c
            for c in clients
            if {c.get("class", "").lower(), c.get("initialClass", "").lower()} & wanted
        ]
    )


def should_focus(closed_ids, invoked_ids, notification_id, dismiss_clicked):
    """Decide whether a user-dismissed notification counts as a click."""
    if notification_id in invoked_ids:
        return False  # already focused when its action was invoked
    if dismiss_clicked:
        return False
    # Several notifications closed at once means "close all", not a click.
    return len(closed_ids) == 1


class Focuser:
    def __init__(self, hyprctl, tmux, marker):
        self.hyprctl = hyprctl
        self.tmux = tmux
        self.marker = marker

    def clients(self):
        result = subprocess.run(
            [self.hyprctl, "-j", "clients"], capture_output=True, text=True, check=False
        )
        try:
            return json.loads(result.stdout)
        except ValueError:
            return []

    def dismiss_clicked(self):
        try:
            return time.time() - self.marker.stat().st_mtime < DISMISS_CLICK_SECONDS
        except OSError:
            return False

    def focus(self, info):
        clients = self.clients()
        window = window_for_pids(clients, info["pids"])
        if window is None and info.get("tmux"):
            window = self.focus_tmux(clients, *info["tmux"])
        if window is None:
            window = window_for_names(clients, [info["desktop_entry"], info["app_name"]])
        if window is None:
            return
        subprocess.run(
            [
                self.hyprctl,
                "dispatch",
                'hl.dsp.focus({ window = "address:%s" })' % window["address"],
            ],
            capture_output=True,
            check=False,
        )

    def focus_tmux(self, clients, socket, pane):
        tmux = [self.tmux, "-S", socket]
        listing = subprocess.run(
            tmux + ["list-clients", "-F", "#{client_pid} #{client_tty}"],
            capture_output=True,
            text=True,
            check=False,
        ).stdout.split("\n")
        for line in listing:
            pid, _, tty = line.partition(" ")
            if not pid.isdigit():
                continue
            window = window_for_pids(clients, ancestry(int(pid)))
            if window:
                for command in (
                    ["switch-client", "-c", tty, "-t", pane],
                    ["select-window", "-t", pane],
                    ["select-pane", "-t", pane],
                ):
                    subprocess.run(tmux + command, capture_output=True, check=False)
                return window
        return None


def hint(hints, name):
    value = hints.get(name)
    return value[1] if isinstance(value, tuple) else value


def run(focuser):
    from jeepney import DBusAddress, HeaderFields, MessageType, new_method_call
    from jeepney.io.blocking import open_dbus_connection

    bus = DBusAddress("/org/freedesktop/DBus", bus_name="org.freedesktop.DBus")
    queries = open_dbus_connection(bus="SESSION")
    monitor = open_dbus_connection(bus="SESSION")
    rules = [
        f"type='method_call',interface='{NOTIFICATIONS}',member='Notify'",
        f"type='method_return',sender='{NOTIFICATIONS}'",
        f"type='signal',interface='{NOTIFICATIONS}',member='ActionInvoked'",
        f"type='signal',interface='{NOTIFICATIONS}',member='NotificationClosed'",
    ]
    monitor.send_and_get_reply(
        new_method_call(
            bus.with_interface("org.freedesktop.DBus.Monitoring"),
            "BecomeMonitor",
            "asu",
            (rules, 0),
        )
    )

    def bus_pid(sender):
        try:
            reply = queries.send_and_get_reply(
                new_method_call(
                    bus.with_interface("org.freedesktop.DBus"),
                    "GetConnectionUnixProcessID",
                    "s",
                    (sender,),
                ),
                timeout=1,
            )
            if reply.header.message_type == MessageType.method_return:
                return reply.body[0]
        except (OSError, TimeoutError):
            pass
        return None

    pending = {}  # (caller, serial) -> info, until dunst replies with the id
    tracked = {}  # notification id -> info
    invoked = set()
    closed = []  # (id, time) of user dismissals awaiting a decision

    while True:
        timeout = None
        if closed:
            timeout = max(0.0, closed[-1][1] + SETTLE_SECONDS - time.monotonic())
        try:
            message = monitor.receive(timeout=timeout)
        except TimeoutError:
            ids = [i for i, _ in closed]
            info = tracked.get(ids[-1])
            if info and should_focus(ids, invoked, ids[-1], focuser.dismiss_clicked()):
                focuser.focus(info)
            for notification_id in ids:
                tracked.pop(notification_id, None)
                invoked.discard(notification_id)
            closed.clear()
            continue

        header = message.header
        fields = header.fields
        if header.message_type == MessageType.method_call:
            if len(message.body) != 8:
                continue
            app_name, _, _, _, _, _, hints, _ = message.body
            # Read /proc straight away: notify-send exits as soon as dunst
            # replies, taking its parent chain with it.
            pid = hint(hints, "sender-pid")
            chain = ancestry(pid) if pid else []
            if len(chain) < 2:
                # No hint (or a sandboxed pid): ask the bus who sent it.
                pid = bus_pid(fields.get(HeaderFields.sender)) or pid
                chain = ancestry(pid) if pid else []
            pending[(fields.get(HeaderFields.sender), header.serial)] = {
                "app_name": app_name,
                "desktop_entry": hint(hints, "desktop-entry") or "",
                "pids": chain,
                "tmux": tmux_location(pid, chain) if pid else None,
            }
            while len(pending) > MAX_TRACKED:
                pending.pop(next(iter(pending)))
        elif header.message_type == MessageType.method_return:
            key = (fields.get(HeaderFields.destination), fields.get(HeaderFields.reply_serial))
            if key in pending:
                tracked[message.body[0]] = pending.pop(key)
                while len(tracked) > MAX_TRACKED:
                    tracked.pop(next(iter(tracked)))
        elif fields.get(HeaderFields.member) == "ActionInvoked":
            notification_id = message.body[0]
            if notification_id in tracked and notification_id not in invoked:
                invoked.add(notification_id)
                focuser.focus(tracked[notification_id])
        elif fields.get(HeaderFields.member) == "NotificationClosed":
            notification_id, reason = message.body
            if reason == REASON_DISMISSED_BY_USER:
                closed.append((notification_id, time.monotonic()))
            else:
                tracked.pop(notification_id, None)
                invoked.discard(notification_id)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hyprctl", default="hyprctl")
    parser.add_argument("--tmux", default="tmux")
    parser.add_argument("--marker", type=Path, required=True)
    args = parser.parse_args()
    run(Focuser(args.hyprctl, args.tmux, args.marker))


if __name__ == "__main__":
    main()
