#!/usr/bin/env python3
"""Run one user's shell in a temporary split-tunnel network namespace."""

from contextlib import ExitStack, contextmanager
import fcntl
import ipaddress
import os
from pathlib import Path
import pwd
import re
import select
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def prepare_nsswitch(source, target):
    """Query VPN DNS before mDNS can terminate a lookup as not found."""
    lines = source.read_text().splitlines(keepends=True)
    for index, line in enumerate(lines):
        match = re.match(r"(\s*hosts\s*:\s*)(.*)", line)
        if match:
            services = match.group(2)
            services = re.sub(r"\s+dns\s*(?=\s*(?:#|$))", "", services)
            services = re.sub(r"(?<!\S)files(?!\S)\s*", "", services)
            lines[index] = f"{match.group(1)}files dns {services.rstrip()}\n"
            break
    else:
        raise RuntimeError("Could not find hosts configuration in nsswitch.conf")
    target.write_text("".join(lines))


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


def stop(process):
    process.terminate()
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()


@contextmanager
def wireguard_lock():
    state_dir = Path("/run/vpn-shell")
    state_dir.mkdir(mode=0o700, exist_ok=True)

    # Reusing one WireGuard identity in multiple active tunnels makes the
    # server switch its endpoint between them.
    with (state_dir / "wireguard-thinkpad.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if subprocess.run(["ip", "link", "show", "dev", "wg0"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            raise RuntimeError("Stop the desktop wg0 VPN before starting vpn-shell")

        yield


def uofu_login(username):
    if not (os.environ.get("WAYLAND_DISPLAY") or os.environ.get("DISPLAY")):
        raise RuntimeError("U of U login needs a graphical session for SSO and Duo")
    print("Sign in with your uNID and complete Duo in the login window.", flush=True)
    # Quiet mode prevents the helper from printing the cookie to stderr.
    result = run("runuser", "-u", username, "--", "gp-saml-gui", "--quiet",
                 "--no-cookies", "--gateway", "--clientos", "Windows", "vpn.utah.edu",
                 stdout=subprocess.PIPE, text=True)
    # Parse shell-quoted fields as data. Never execute output from the user.
    fields = dict(item.split("=", 1) for item in shlex.split(result.stdout))
    if (fields.get("HOST") != "https://vpn.utah.edu/gateway:prelogin-cookie"
            or not fields.get("USER") or not fields.get("COOKIE")):
        raise RuntimeError("Expected a GlobalProtect gateway login for vpn.utah.edu")
    return fields["USER"], fields["COOKIE"]


@contextmanager
def uofu_tunnel(name, resolv, script, username):
    unid, cookie = uofu_login(username)
    with tempfile.TemporaryDirectory(prefix="uofu-", dir="/run") as temp:
        ready = Path(temp) / "ready"
        # Only the supervisor controls the tunnel. Ctrl-C belongs to the command.
        vpn = subprocess.Popen(
            ["ip", "netns", "exec", name, "openconnect", "--protocol=gp", "--os=win",
             "--usergroup=gateway:prelogin-cookie", f"--user={unid}",
             "--passwd-on-stdin", "--non-inter", f"--script={script} {resolv} {ready}",
             "vpn.utah.edu"],
            stdin=subprocess.PIPE, text=True, start_new_session=True,
        )
        try:
            with vpn.stdin:
                vpn.stdin.write(cookie + "\n")
            del cookie
            deadline = time.monotonic() + 90
            while not ready.exists():
                if vpn.poll() is not None:
                    raise RuntimeError("OpenConnect exited before the U of U tunnel was ready")
                if time.monotonic() >= deadline:
                    raise RuntimeError("Timed out connecting to the U of U VPN")
                time.sleep(0.1)
            yield
        finally:
            stop(vpn)


def start_wireguard(name, resolv, source):
    with tempfile.TemporaryDirectory(prefix="vpn-shell-", dir="/run") as temp:
        config = Path(temp) / "wg0.conf"
        dns = Path(temp) / "resolv.conf"
        prepare_config(source, config, dns)
        run("ip", "netns", "exec", name, "wg-quick", "up", str(config))
        shutil.copyfile(dns, resolv)


def main():
    if os.geteuid() != 0 or not os.environ.get("SUDO_UID"):
        raise RuntimeError("Run vpn-shell as your regular user, not as root")
    uid = int(os.environ["SUDO_UID"])
    if uid == 0:
        raise RuntimeError("Run vpn-shell as your regular user, not as root")
    user = pwd.getpwuid(uid)
    if len(sys.argv) < 3:
        raise RuntimeError("Missing VPN configuration")
    source = Path(sys.argv[1])
    script = sys.argv[2]
    uofu = sys.argv[3:4] == ["--uofu"]
    command = (sys.argv[4:] if uofu else sys.argv[3:]) or [user.pw_shell, "-i"]
    name = f"vpn-shell-{uid}-{os.getpid()}"
    netns_dir = Path("/etc/netns") / name

    def interrupted(signum, _frame):
        raise SystemExit(128 + signum)

    for sig in (signal.SIGHUP, signal.SIGTERM):
        signal.signal(sig, interrupted)

    with ExitStack() as session:
        if not uofu:
            session.enter_context(wireguard_lock())

        netns_dir.mkdir(mode=0o700, parents=True)
        session.callback(shutil.rmtree, netns_dir, ignore_errors=True)
        prepare_nsswitch(Path("/etc/nsswitch.conf"), netns_dir / "nsswitch.conf")
        # Slirp's DNS proxy works before the VPN's DNS becomes reachable.
        resolv = netns_dir / "resolv.conf"
        resolv.write_text("nameserver 10.0.2.3\n")
        run("ip", "netns", "add", name)
        session.callback(subprocess.run, ["ip", "netns", "delete", name], check=False)
        # Network namespaces start with an empty unprivileged ping range.
        run("ip", "netns", "exec", name, "sysctl", "-qw",
            "net.ipv4.ping_group_range=0 2147483647")
        ready_read, ready_write = os.pipe()
        try:
            slirp = subprocess.Popen(
                ["slirp4netns", "--configure", "--enable-ipv6", "--disable-host-loopback",
                 f"--ready-fd={ready_write}", "--netns-type=path", f"/run/netns/{name}", "tap0"],
                pass_fds=(ready_write,),
            )
            session.callback(stop, slirp)
            os.close(ready_write)
            ready_write = -1
            if not select.select([ready_read], [], [], 15)[0] or os.read(ready_read, 1) != b"1":
                raise RuntimeError("Could not start the isolated network")
        finally:
            os.close(ready_read)
            if ready_write != -1:
                os.close(ready_write)

        if uofu:
            session.enter_context(uofu_tunnel(name, resolv, script, user.pw_name))
        else:
            start_wireguard(name, resolv, source)

        print("VPN shell ready. Type exit to close it.", flush=True)
        # Let Ctrl-C interrupt the foreground command, not the supervisor.
        signal.signal(signal.SIGINT, lambda _signum, _frame: None)
        # The host's nscd socket is shared through the filesystem, and its
        # daemon resolves names in the host network namespace. Hide the
        # socket in this mount namespace so libc uses this shell's DNS.
        with tempfile.TemporaryDirectory(prefix="vpn-shell-nscd-", dir="/run") as empty:
            os.chmod(empty, 0o755)
            return subprocess.run(
                ["ip", "netns", "exec", name, "sh", "-c",
                 'if [ -S /run/nscd/socket ]; then mount --bind "$1" /run/nscd || exit; fi; '
                 'shift; exec runuser -u "$@"',
                 "vpn-shell", empty, user.pw_name, "--", *command],
                check=False,
            ).returncode


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"vpn-shell: {error}", file=sys.stderr)
        sys.exit(1)
