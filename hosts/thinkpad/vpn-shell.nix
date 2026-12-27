{ config, lib, pkgs, ... }:
let
  uofuScript = pkgs.writeShellScript "uofu-vpnc" ''
    set -e
    # The stock script can call the host's resolvconf or systemd-resolved.
    # Give it only the routing work and write DNS to our private file.
    dns="''${INTERNAL_IP4_DNS:-} ''${INTERNAL_IP6_DNS:-}"
    unset INTERNAL_IP4_DNS INTERNAL_IP6_DNS
    ${lib.getExe pkgs.vpnc-scripts}
    if [ "$reason" = connect ]; then
      ip link show dev "$TUNDEV" > /dev/null
      if [ "$dns" != " " ]; then
        set -f
        {
          for server in $dns; do
            printf 'nameserver %s\n' "$server"
          done
          if [ -n "''${CISCO_DEF_DOMAIN:-}" ]; then
            printf 'search %s\n' "$CISCO_DEF_DOMAIN"
          fi
        } > "$1"
      fi
      touch "$2"
    fi
  '';

  vpnShell = pkgs.writeShellApplication {
    name = "vpn-shell";
    runtimeInputs = with pkgs; [
      bash
      coreutils
      gnugrep
      gnused
      gp-saml-gui
      iproute2
      openconnect
      procps
      python3
      slirp4netns
      systemd
      util-linux
      wireguard-tools
    ];
    text = ''
      if [ "''${1:-}" != --setup ]; then
        # Pass the resolved store path so it matches the NOPASSWD rule below.
        # The variables the old --preserve-env list carried are kept by env_keep.
        exec /run/wrappers/bin/sudo -- "$(readlink -f "$0")" --setup "$@"
      fi
      shift
      exec ${lib.getExe pkgs.python3} ${./vpn-shell.py} \
        ${lib.escapeShellArg config.sops.secrets."wireguard/thinkpad".path} ${uofuScript} "$@"
    '';
  };
in
{
  environment.systemPackages = [ vpnShell ];

  # Let vpn-shell start without a password (so agents can use it). The rule
  # covers only this script, and the script runs the user's command as the
  # user, not as root. No SETENV: that would let callers set PYTHONPATH and
  # run code in the root Python process.
  security.sudo.extraRules = [
    {
      users = [ "khabib" ];
      commands = [
        {
          command = "${vpnShell}/bin/vpn-shell";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
  security.sudo.extraConfig = ''
    Defaults!${vpnShell}/bin/vpn-shell env_keep += "TERM COLORTERM DISPLAY WAYLAND_DISPLAY XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS"
  '';
}
