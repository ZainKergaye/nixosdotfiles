#!/usr/bin/env python3
"""Run one user's shell in a temporary split-tunnel network namespace."""

import fcntl
import ipaddress
import os
from pathlib import Path
import pwd
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def prepare_config(source, target, resolv):
    """Keep wg-quick DNS changes inside the namespace's mount namespace."""
    interface = False
    nameservers = []
    domains = []
    lines = []
    for line in source.read_text().splitlines(keepends=True):
        section = re.match(r"\s*\[([^]]+)\]", line)
        if section:
            interface = section.group(1).lower() == "interface"
        match = re.match(r"\s*DNS\s*=\s*([^#\n]*)", line, re.IGNORECASE) if interface else None
        if not match:
            lines.append(line)
            continue
        for value in match.group(1).split(","):
            value = value.strip()
            if not value:
                continue
            try:
                ipaddress.ip_address(value)
                nameservers.append(value)
            except ValueError:
                if not re.fullmatch(r"[A-Za-z0-9_.-]+", value):
                    raise ValueError("Invalid DNS search domain in WireGuard configuration")
                domains.append(value)
    target.write_text("".join(lines))
    target.chmod(0o600)
    resolv.write_text(
        "".join(f"nameserver {address}\n" for address in (nameservers or ["10.0.2.3"]))
        + (f"search {' '.join(domains)}\n" if domains else "")
    )


def main():
    if os.geteuid() != 0 or not os.environ.get("SUDO_UID"):
        raise RuntimeError("Run vpn-shell as your regular user, not as root")
    uid = int(os.environ["SUDO_UID"])
    if uid == 0:
        raise RuntimeError("Run vpn-shell as your regular user, not as root")
    user = pwd.getpwuid(uid)
    if len(sys.argv) < 2:
        raise RuntimeError("Missing WireGuard configuration")
    source = Path(sys.argv[1])
    command = sys.argv[2:] or [user.pw_shell, "-i"]
    name = f"vpn-shell-{uid}-{os.getpid()}"
    netns_dir = Path("/etc/netns") / name
    netns_created = False
    netns_dir_created = False
    slirp = None
    state_dir = Path("/run/vpn-shell")
    state_dir.mkdir(mode=0o700, exist_ok=True)

    # Reusing one WireGuard identity in multiple active tunnels makes the
    # server switch its endpoint between them.
    with (state_dir / "wireguard-thinkpad.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if subprocess.run(["ip", "link", "show", "dev", "wg0"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            raise RuntimeError("Stop the desktop wg0 VPN before starting vpn-shell")

        def interrupted(signum, _frame):
            raise SystemExit(128 + signum)

        for sig in (signal.SIGHUP, signal.SIGTERM):
            signal.signal(sig, interrupted)

        try:
            netns_dir.mkdir(mode=0o700, parents=True)
            netns_dir_created = True
            # Slirp's DNS proxy works before the VPN's DNS becomes reachable.
            (netns_dir / "resolv.conf").write_text("nameserver 10.0.2.3\n")
            run("ip", "netns", "add", name)
            netns_created = True
            ready_read, ready_write = os.pipe()
            try:
                slirp = subprocess.Popen(
                    ["slirp4netns", "--configure", "--enable-ipv6", "--disable-host-loopback",
                     f"--ready-fd={ready_write}", "--netns-type=path", f"/run/netns/{name}", "tap0"],
                    pass_fds=(ready_write,),
                )
                os.close(ready_write)
                ready_write = -1
                if not select.select([ready_read], [], [], 15)[0] or os.read(ready_read, 1) != b"1":
                    raise RuntimeError("Could not start the isolated network")
            finally:
                os.close(ready_read)
                if ready_write != -1:
                    os.close(ready_write)

            with tempfile.TemporaryDirectory(prefix="vpn-shell-", dir="/run") as temp:
                config = Path(temp) / "wg0.conf"
                dns = Path(temp) / "resolv.conf"
                prepare_config(source, config, dns)
                run("ip", "netns", "exec", name, "wg-quick", "up", str(config))
                shutil.copyfile(dns, netns_dir / "resolv.conf")

            print("VPN shell connected. Type exit to close it.", flush=True)
            # Let Ctrl-C interrupt the foreground command, not the supervisor.
            signal.signal(signal.SIGINT, lambda _signum, _frame: None)
            return subprocess.run(
                ["ip", "netns", "exec", name, "runuser", "-u", user.pw_name, "--", *command],
                check=False,
            ).returncode
        finally:
            if netns_created:
                subprocess.run(["ip", "netns", "delete", name], check=False)
            if slirp is not None:
                slirp.terminate()
                try:
                    slirp.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    slirp.kill()
                    slirp.wait()
            if netns_dir_created:
                shutil.rmtree(netns_dir, ignore_errors=True)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"vpn-shell: {error}", file=sys.stderr)
        sys.exit(1)
