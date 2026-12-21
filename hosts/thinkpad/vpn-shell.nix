{ config, lib, pkgs, ... }:
let
  vpnShell = pkgs.writeShellApplication {
    name = "vpn-shell";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      iproute2
      python3
      slirp4netns
      systemd
      util-linux
      wireguard-tools
    ];
    text = ''
      if [ "''${1:-}" != --setup ]; then
        exec /run/wrappers/bin/sudo --preserve-env=TERM,COLORTERM,DISPLAY,WAYLAND_DISPLAY,XDG_RUNTIME_DIR,DBUS_SESSION_BUS_ADDRESS -- "$0" --setup "$@"
      fi
      shift
      exec ${lib.getExe pkgs.python3} ${./vpn-shell.py} \
        ${lib.escapeShellArg config.sops.secrets."wireguard/thinkpad".path} "$@"
    '';
  };
in
{
  environment.systemPackages = [ vpnShell ];
}
