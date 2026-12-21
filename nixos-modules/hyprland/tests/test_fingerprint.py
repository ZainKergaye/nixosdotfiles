#!/usr/bin/env python3
"""Exercise the patched Hyprlock against fake fprintd/login1 on a private bus.

Requires sway, wtype, dbus-daemon, and Python with dbus-next on PATH. Example:

  nix shell --impure --expr '
    let p = (builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.x86_64-linux;
    in p.buildEnv { name = "fingerprint-test-tools"; paths = [ p.sway-unwrapped p.wtype (p.python3.withPackages (ps: [ ps.dbus-next ])) ]; }
  ' --command python3 nixos-modules/hyprland/tests/test_fingerprint.py --hyprlock /path/to/patched/bin/hyprlock

This creates its own headless compositor and D-Bus daemon; it does not access the
real fingerprint reader or lock the current desktop.
"""

import argparse
import asyncio
import os
from pathlib import Path
import shutil
import signal
import tempfile

from dbus_next import Message, MessageType
from dbus_next.aio import MessageBus
from dbus_next.constants import PropertyAccess
from dbus_next.service import ServiceInterface, dbus_property, method, signal as dbus_signal


class Login(ServiceInterface):
    def __init__(self):
        super().__init__("org.freedesktop.login1.Manager")

    @dbus_property(access=PropertyAccess.READ)
    def PreparingForSleep(self) -> "b":
        return False

    @dbus_signal()
    def PrepareForSleep(self, start: "b") -> "b":
        return start


class Manager(ServiceInterface):
    def __init__(self):
        super().__init__("net.reactivated.Fprint.Manager")

    @method()
    def GetDefaultDevice(self) -> "o":
        return "/net/reactivated/Fprint/Device/0"


class Device(ServiceInterface):
    def __init__(self, *, delay_claim=False, delay_start=False, claim_failures=0, start_failures=0):
        super().__init__("net.reactivated.Fprint.Device")
        self.claims = self.starts = self.stops = self.releases = 0
        self.claim_failures = claim_failures
        self.start_failures = start_failures
        self.claim_gate = asyncio.Event()
        self.start_gate = asyncio.Event()
        if not delay_claim:
            self.claim_gate.set()
        if not delay_start:
            self.start_gate.set()

    @method()
    async def Claim(self, username: "s"):
        self.claims += 1
        await self.claim_gate.wait()

    @method()
    async def VerifyStart(self, finger: "s"):
        self.starts += 1
        await self.start_gate.wait()

    @method()
    def VerifyStop(self):
        self.stops += 1

    @method()
    def Release(self):
        self.releases += 1

    @dbus_signal()
    def VerifyStatus(self, status: "s", done: "b") -> "sb":
        return [status, done]


async def wait_for(description, predicate, timeout=10):
    async def poll():
        while not predicate():
            await asyncio.sleep(0.02)

    try:
        await asyncio.wait_for(poll(), timeout)
    except TimeoutError as exc:
        raise AssertionError(f"Timed out waiting for {description}") from exc


class Scenario:
    def __init__(self, root, base_env, hyprlock, *, inactive_timeout=0, scan_duration=0,
                 cooldown_duration=0, error_cooldown_duration=0, reconnect_delay=0, **device_options):
        self.root = root
        self.env = base_env.copy()
        self.hyprlock = hyprlock
        self.timeout = inactive_timeout
        self.scan_duration = scan_duration
        self.cooldown_duration = cooldown_duration
        self.error_cooldown_duration = error_cooldown_duration
        self.reconnect_delay = reconnect_delay
        self.no_prints = device_options.pop("no_prints", False)
        self.device = Device(**device_options)
        self.login = Login()
        self.logfile = None
        self.locker = None
        self.daemon = None
        self.bus = None
        self.log_path = root / "hyprlock.log"

    async def __aenter__(self):
        self.daemon = await asyncio.create_subprocess_exec(
            "dbus-daemon", "--config-file=/run/current-system/sw/share/dbus-1/session.conf",
            "--nofork", "--print-address=1", stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
        )
        address = (await self.daemon.stdout.readline()).decode().strip()
        if not address:
            raise RuntimeError(f"Private D-Bus failed to start: {(await self.daemon.stderr.read()).decode()}")
        self.bus = await MessageBus(bus_address=address).connect()

        def reject_simulated_failure(message):
            if (self.no_prints and message.message_type == MessageType.METHOD_CALL
                    and message.interface == "net.reactivated.Fprint.Device" and message.member == "VerifyStart"):
                self.device.starts += 1
                return Message.new_error(message, "net.reactivated.Fprint.Error.NoEnrolledPrints", "No fingerprints enrolled")
            if message.message_type == MessageType.METHOD_CALL and message.interface == "net.reactivated.Fprint.Device":
                if message.member == "Claim" and self.device.claim_failures:
                    self.device.claims += 1
                    self.device.claim_failures -= 1
                    return Message.new_error(message, "net.reactivated.Fprint.Error.AlreadyInUse", "Reader not ready")
                if message.member == "VerifyStart" and self.device.start_failures:
                    self.device.starts += 1
                    self.device.start_failures -= 1
                    return Message.new_error(message, "net.reactivated.Fprint.Error.Internal", "Reader not ready")
            return False

        self.bus.add_message_handler(reject_simulated_failure)
        await self.bus.request_name("net.reactivated.Fprint")
        await self.bus.request_name("org.freedesktop.login1")
        self.bus.export("/net/reactivated/Fprint/Device/0", self.device)
        self.bus.export("/net/reactivated/Fprint/Manager", Manager())
        self.bus.export("/org/freedesktop/login1", self.login)
        self.env["DBUS_SYSTEM_BUS_ADDRESS"] = address
        config = self.root / "hyprlock.conf"
        config.write_text(f"""general {{
  immediate_render = true
}}
auth {{
  pam {{
    enabled = false
  }}
  fingerprint {{
    enabled = true
    inactive_timeout = {self.timeout}
    scan_duration = {self.scan_duration}
    cooldown_duration = {self.cooldown_duration}
    error_cooldown_duration = {self.error_cooldown_duration}
    reconnect_delay = {self.reconnect_delay}
    ready_message = Scan fingerprint
  }}
}}
background {{
  monitor =
  color = rgb(111111)
}}
label {{
  monitor =
  text = $FPRINTPROMPT
}}
""")
        self.logfile = self.log_path.open("w")
        self.locker = await asyncio.create_subprocess_exec(
            self.hyprlock, "--no-fade-in", "--config", str(config), env=self.env,
            stdout=self.logfile, stderr=self.logfile,
        )
        return self

    async def __aexit__(self, exc_type, exc, tb):
        try:
            if self.locker and self.locker.returncode is None:
                # This unlocks only the isolated compositor used by the test.
                self.locker.send_signal(signal.SIGUSR1)
                try:
                    await asyncio.wait_for(self.locker.wait(), timeout=5)
                except TimeoutError:
                    self.locker.terminate()
                    await self.locker.wait()
            if self.logfile:
                self.logfile.close()
            if exc and self.log_path.exists():
                print(self.log_path.read_text(), flush=True)
        finally:
            if self.bus:
                self.bus.disconnect()
            if self.daemon and self.daemon.returncode is None:
                self.daemon.terminate()
                await self.daemon.wait()

    async def start(self, number):
        await wait_for(f"VerifyStart #{number}", lambda: self.device.starts >= number or self.locker.returncode is not None)
        assert self.locker.returncode is None, f"Hyprlock exited early: {self.locker.returncode}"

    async def activity(self):
        # The first key creates the headless seat's keyboard; the second is
        # delivered after its keymap and focus are established.
        proc = await asyncio.create_subprocess_exec("wtype", "-k", "Escape", "-s", "300", "-k", "Escape", env=self.env)
        assert await proc.wait() == 0

    async def mismatch(self, next_start=None):
        self.device.VerifyStatus("verify-no-match", True)
        if next_start:
            await self.start(next_start)
        else:
            await wait_for("final failed scan to stop", lambda: self.device.stops >= 5)


async def recovery_and_idle(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, inactive_timeout=2) as test:
        d = test.device
        await test.start(1)
        d.VerifyStatus("verify-unknown-error", True)
        await test.start(2)
        assert (d.claims, d.releases) == (2, 1)
        assert test.locker.returncode is None
        await wait_for("idle pause and release", lambda: d.releases == 2)
        await test.activity()
        await test.start(3)
        d.VerifyStatus("verify-match", True)
        await asyncio.wait_for(test.locker.wait(), timeout=10)
        assert test.locker.returncode == 0
    print("PASS: unknown-error recovery, idle pause, keyboard resume, verified unlock")


async def failed_attempt_limit(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, scan_duration=5, cooldown_duration=2) as test:
        d = test.device
        await test.start(1)
        await test.mismatch(2)
        await test.mismatch(3)
        d.VerifyStatus("verify-unknown-error", True)
        await test.start(4)
        await test.mismatch(5)
        await test.mismatch()
        await test.activity()
        test.login.PrepareForSleep(True)
        await asyncio.sleep(0.2)
        test.login.PrepareForSleep(False)
        await asyncio.sleep(3)
        assert d.starts == 5, "Failed-attempt limit was lost during recovery"
        assert test.locker.returncode is None, "A failed scan must not unlock"
    print("PASS: four failed fingerprints remain limited across recovery, cycling and wake")


async def bounded_errors(root, env, hyprlock):
    async with Scenario(root, env, hyprlock) as test:
        d = test.device
        await test.start(1)
        for next_start in (2, 3, 4):
            d.VerifyStatus("verify-unknown-error", True)
            await test.start(next_start)
        d.VerifyStatus("verify-unknown-error", True)
        await wait_for("persistent error cleanup", lambda: d.releases == 4)
        await test.activity()
        await asyncio.sleep(1)
        assert d.starts == 4 and test.locker.returncode is None
    print("PASS: persistent errors stop after three recovery attempts")


async def pending_operation(root, env, hyprlock, *, operation):
    options = {"delay_claim": operation == "Claim", "delay_start": operation == "VerifyStart"}
    async with Scenario(root, env, hyprlock, inactive_timeout=2, **options) as test:
        d = test.device
        await wait_for(operation, lambda: d.claims == 1 if operation == "Claim" else d.starts == 1)
        await asyncio.sleep(2.3)
        assert d.releases == 0, "Released a device while its asynchronous operation was pending"
        (d.claim_gate if operation == "Claim" else d.start_gate).set()
        await wait_for("paused reader cleanup", lambda: d.releases == 1)
        assert d.starts == (0 if operation == "Claim" else 1)
        await test.activity()
        await test.start(1 if operation == "Claim" else 2)
    print(f"PASS: idle pause during pending {operation} cleans up and resumes")


async def activity_before_pending_reply(root, env, hyprlock, *, operation):
    options = {"delay_claim": operation == "Claim", "delay_start": operation == "VerifyStart"}
    async with Scenario(root, env, hyprlock, inactive_timeout=2, **options) as test:
        d = test.device
        await wait_for(operation, lambda: d.claims == 1 if operation == "Claim" else d.starts == 1)
        await asyncio.sleep(2.3)
        await test.activity()
        (d.claim_gate if operation == "Claim" else d.start_gate).set()
        await test.start(1)
        await asyncio.sleep(0.3)
        assert (d.claims, d.starts, d.releases) == (1, 1, 0)
    print(f"PASS: activity resumes cleanly before pending {operation} completes")


async def status_before_start_reply(root, env, hyprlock, *, status):
    async with Scenario(root, env, hyprlock, delay_start=True) as test:
        d = test.device
        await test.start(1)
        d.VerifyStatus(status, True)
        await wait_for("verification stop", lambda: d.stops == 1)
        # Let the retry timer expire while VerifyStart is still in flight.
        await asyncio.sleep(0.8)
        assert d.starts == 1 and d.releases == 0
        d.start_gate.set()
        await test.start(2)
        assert d.claims == (2 if status == "verify-unknown-error" else 1)
        assert test.locker.returncode is None
    print(f"PASS: {status} before VerifyStart reply recovers")


async def sleep_and_wake(root, env, hyprlock):
    async with Scenario(root, env, hyprlock) as test:
        await test.start(1)
        test.login.PrepareForSleep(True)
        await wait_for("sleep cleanup", lambda: test.device.releases == 1)
        await test.activity()
        assert test.device.starts == 1
        test.login.PrepareForSleep(False)
        await test.start(2)
        assert test.locker.returncode is None
    print("PASS: suspend releases the reader and wake restarts verification")


async def wake_before_pending_reply(root, env, hyprlock, *, operation):
    options = {"delay_claim": operation == "Claim", "delay_start": operation == "VerifyStart"}
    async with Scenario(root, env, hyprlock, **options) as test:
        d = test.device
        await wait_for(operation, lambda: d.claims == 1 if operation == "Claim" else d.starts == 1)
        test.login.PrepareForSleep(True)
        await asyncio.sleep(0.2)
        test.login.PrepareForSleep(False)
        await asyncio.sleep(0.2)
        assert d.releases == 0, "Cannot release the reader while an operation is pending"
        (d.claim_gate if operation == "Claim" else d.start_gate).set()
        await test.start(1)
        d.VerifyStatus("verify-match", True)
        await asyncio.wait_for(test.locker.wait(), timeout=10)
        assert test.locker.returncode == 0
    print(f"PASS: wake during pending {operation} still accepts a verified fingerprint")


async def automatic_cycling(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, scan_duration=2, cooldown_duration=2) as test:
        d = test.device
        await test.start(1)
        # Finger activity must not extend the fixed thermal deadline.
        await asyncio.sleep(1.2)
        d.VerifyStatus("verify-retry-scan", False)
        await wait_for("scheduled cooling", lambda: d.releases == 1)
        await test.activity()
        await test.start(2)
        await wait_for("second scheduled cooling", lambda: d.releases == 2)
        await test.activity()
        assert d.starts == 2, "Repeated input must respect the accumulated cooldown"
        await test.start(3)
        assert test.locker.returncode is None
    print("PASS: cycling, one responsive scan on activity and bounded cooling")


async def wake_from_scheduled_cooldown(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, scan_duration=1, cooldown_duration=8) as test:
        d = test.device
        await test.start(1)
        await wait_for("scheduled cooling", lambda: d.releases == 1)
        test.login.PrepareForSleep(True)
        await asyncio.sleep(0.2)
        test.login.PrepareForSleep(False)
        await asyncio.wait_for(test.start(2), timeout=3)
        assert test.locker.returncode is None
    print("PASS: wake re-arms a reader in scheduled cooling")


async def wake_from_idle_pause(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, inactive_timeout=1) as test:
        d = test.device
        await test.start(1)
        await wait_for("inactivity pause", lambda: d.releases == 1)
        test.login.PrepareForSleep(True)
        await asyncio.sleep(0.2)
        test.login.PrepareForSleep(False)
        await test.start(2)
    print("PASS: wake re-arms a reader paused by inactivity")


async def error_cooldown_and_wake(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, error_cooldown_duration=3) as test:
        d = test.device
        await test.start(1)
        for next_start in (2, 3, 4):
            d.VerifyStatus("verify-unknown-error", True)
            await test.start(next_start)
        d.VerifyStatus("verify-unknown-error", True)
        await wait_for("reader error cooldown", lambda: d.releases == 4)
        await test.activity()
        test.login.PrepareForSleep(True)
        await asyncio.sleep(0.2)
        test.login.PrepareForSleep(False)
        await asyncio.sleep(0.5)
        assert d.starts == 4, "Wake must not bypass a possible thermal shutdown"
        await test.start(5)
        assert test.locker.returncode is None
    print("PASS: repeated reader errors cool down and recover without a wake bypass")


async def wake_after_disconnect(root, env, hyprlock):
    async with Scenario(root, env, hyprlock) as test:
        d = test.device
        await test.start(1)
        d.VerifyStatus("verify-disconnected", True)
        await wait_for("disconnect cleanup", lambda: d.releases == 1)
        test.login.PrepareForSleep(True)
        await asyncio.sleep(0.2)
        test.login.PrepareForSleep(False)
        await test.start(2)
    print("PASS: wake retries a disconnected reader")


async def reconnect_after_wake(root, env, hyprlock, *, operation):
    async with Scenario(root, env, hyprlock, reconnect_delay=1) as test:
        d = test.device
        await test.start(1)
        test.login.PrepareForSleep(True)
        await wait_for("sleep cleanup", lambda: d.releases == 1)
        if operation == "Claim":
            d.claim_failures = 1
        else:
            d.start_failures = 1
        test.login.PrepareForSleep(False)
        if operation == "Claim":
            await wait_for("failed wake claim and retry", lambda: d.claims >= 3)
            await test.start(2)
        else:
            await test.start(2)
            await test.start(3)
        assert test.locker.returncode is None
    print(f"PASS: a temporary {operation} failure after wake is retried")


async def cooldown_during_pending_start(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, scan_duration=1, cooldown_duration=1,
                        delay_start=True) as test:
        d = test.device
        await test.start(1)
        await asyncio.sleep(1.3)
        assert d.releases == 0, "Cannot release while VerifyStart is pending"
        d.start_gate.set()
        await wait_for("cooldown cleanup after pending start", lambda: d.releases == 1)
        await test.start(2)
    print("PASS: cooldown waits for a pending VerifyStart reply before releasing")


async def activity_extends_timeout(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, inactive_timeout=2) as test:
        await test.start(1)
        await asyncio.sleep(1.2)
        await test.activity()
        await asyncio.sleep(1.1)
        assert test.device.releases == 0, "Reader paused despite recent activity"
        await wait_for("idle pause after activity", lambda: test.device.releases == 1)
    print("PASS: activity extends the inactivity deadline")


async def scan_extends_timeout(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, inactive_timeout=2) as test:
        await test.start(1)
        await asyncio.sleep(1.2)
        test.device.VerifyStatus("verify-retry-scan", False)
        await asyncio.sleep(1.1)
        assert test.device.releases == 0, "Reader paused despite a recent scan"
        await wait_for("idle pause after scan", lambda: test.device.releases == 1)
    print("PASS: a fingerprint scan extends the inactivity deadline")


async def no_enrollment(root, env, hyprlock):
    async with Scenario(root, env, hyprlock, no_prints=True, reconnect_delay=1) as test:
        await test.start(1)
        await wait_for("unavailable reader cleanup", lambda: test.device.releases == 1)
        await test.activity()
        test.login.PrepareForSleep(True)
        await asyncio.sleep(0.2)
        test.login.PrepareForSleep(False)
        await asyncio.sleep(1.5)
        assert test.device.starts == 1 and test.locker.returncode is None
    print("PASS: no enrollment releases the reader and does not repeatedly retry")


async def main(hyprlock):
    for program in (hyprlock, "sway", "wtype", "dbus-daemon"):
        if not shutil.which(program):
            raise RuntimeError(f"Required executable not found: {program}")
    with tempfile.TemporaryDirectory(prefix="hyprlock-fingerprint-test-") as tmp:
        root = Path(tmp)
        runtime = root / "runtime"
        runtime.mkdir(mode=0o700)
        config = root / "sway.conf"
        config.write_text("")
        env = os.environ.copy()
        for key in ("WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DISPLAY", "SWAYSOCK", "DBUS_SESSION_BUS_ADDRESS", "DBUS_SYSTEM_BUS_ADDRESS"):
            env.pop(key, None)
        env.update({"XDG_RUNTIME_DIR": str(runtime), "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "LIBGL_ALWAYS_SOFTWARE": "1"})
        with (root / "sway.log").open("w") as log:
            compositor = await asyncio.create_subprocess_exec("sway", "--unsupported-gpu", "--config", str(config), env=env, stdout=log, stderr=log)
            try:
                await wait_for("headless Wayland socket", lambda: any(p.is_socket() for p in runtime.glob("wayland-*")) or compositor.returncode is not None)
                assert compositor.returncode is None, "Headless compositor exited"
                sockets = [p for p in runtime.glob("wayland-*") if p.is_socket()]
                assert len(sockets) == 1
                env["WAYLAND_DISPLAY"] = sockets[0].name
                await recovery_and_idle(root, env, hyprlock)
                await failed_attempt_limit(root, env, hyprlock)
                await bounded_errors(root, env, hyprlock)
                await pending_operation(root, env, hyprlock, operation="Claim")
                await pending_operation(root, env, hyprlock, operation="VerifyStart")
                await activity_before_pending_reply(root, env, hyprlock, operation="Claim")
                await activity_before_pending_reply(root, env, hyprlock, operation="VerifyStart")
                await status_before_start_reply(root, env, hyprlock, status="verify-no-match")
                await status_before_start_reply(root, env, hyprlock, status="verify-unknown-error")
                await sleep_and_wake(root, env, hyprlock)
                await wake_before_pending_reply(root, env, hyprlock, operation="Claim")
                await wake_before_pending_reply(root, env, hyprlock, operation="VerifyStart")
                await automatic_cycling(root, env, hyprlock)
                await wake_from_scheduled_cooldown(root, env, hyprlock)
                await wake_from_idle_pause(root, env, hyprlock)
                await error_cooldown_and_wake(root, env, hyprlock)
                await wake_after_disconnect(root, env, hyprlock)
                await reconnect_after_wake(root, env, hyprlock, operation="Claim")
                await reconnect_after_wake(root, env, hyprlock, operation="VerifyStart")
                await cooldown_during_pending_start(root, env, hyprlock)
                await activity_extends_timeout(root, env, hyprlock)
                await scan_extends_timeout(root, env, hyprlock)
                await no_enrollment(root, env, hyprlock)
            finally:
                if compositor.returncode is None:
                    compositor.terminate()
                    await compositor.wait()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hyprlock", required=True, help="Path to the patched hyprlock executable")
    args = parser.parse_args()
    asyncio.run(main(args.hyprlock))
