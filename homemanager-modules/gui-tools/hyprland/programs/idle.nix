# Idle dimming, automatic locking, and display power while locked.
{
  pkgs,
  lib,
  config,
  ...
}: let
  hyprlock-bin = lib.getExe' pkgs.hyprlock "hyprlock";
  brightnessctl = lib.getExe' pkgs.brightnessctl "brightnessctl";
  toggle-dim = lib.getExe (
    pkgs.writeShellScriptBin "toggle-dim" ''
      STATE_FILE="/tmp/brightnessctl-saved"

      if [[ "$1" == "reset" || "$1" == "--reset" ]]; then
        # Restore saved brightness if file exists
        if [[ -f "$STATE_FILE" ]]; then
          VALUE=$(${pkgs.coreutils}/bin/cat "$STATE_FILE")
          ${brightnessctl} set "$VALUE"
          ${pkgs.coreutils}/bin/rm -f "$STATE_FILE"
        fi
      else
        # Save current brightness to file if not already saved
        if [[ ! -f "$STATE_FILE" ]]; then
          CURRENT=$(${brightnessctl} g)
          ${pkgs.coreutils}/bin/echo "$CURRENT" > "$STATE_FILE"
        fi
        ${brightnessctl} set "${"$"}{1:-10%}"
      fi
    ''
  );
  hyprctl = lib.getExe' pkgs.hyprland "hyprctl";
  systemctl = lib.getExe' pkgs.systemd "systemctl";
  busctl = lib.getExe' pkgs.systemd "busctl";
  flock = lib.getExe' pkgs.util-linux "flock";
  lock-command = pkgs.writeShellScript "hyprlock-idle-lock" ''
    if ! ${lib.getExe' pkgs.procps "pgrep"} -u "$(${pkgs.coreutils}/bin/id -u)" -x hyprlock >/dev/null; then
      exec ${hyprlock-bin} --no-fade-in
    fi
  '';
  sync-lock-idle = pkgs.writeShellScript "hyprlock-idle-sync" ''
    exec ${pkgs.bash}/bin/bash ${./hyprlock/sync-idle.sh} "$1" ${busctl} ${systemctl} ${flock} ${hyprctl}
  '';
  lock-idle-config = pkgs.writeText "hyprlock-idle.conf" (lib.hm.generators.toHyprconf {
    attrs = {
      general = {
        # The main Hypridle instance owns the screen-saver bus and sleep inhibitor.
        ignore_dbus_inhibit = true;
        ignore_systemd_inhibit = true;
        inhibit_sleep = 0;
      };
      listener = [{
        timeout = 10 * 60;
        ignore_inhibit = true;
        on-timeout = "${sync-lock-idle} timeout";
        on-resume = "${hyprctl} dispatch dpms on";
      }];
    };
  });
in {
  config = lib.mkIf config.hyprland-hm-config.enable {
    services.hypridle = {
      enable = true;
      systemdTarget = "hyprland-session.target";
      settings = {
        general = {
          lock_cmd = "${lock-command}";
          before_sleep_cmd = "${lock-command}";
          after_sleep_cmd = "${hyprctl} dispatch dpms on";
          # Wait for the compositor to confirm the lock before suspending.
          inhibit_sleep = 3;
          on_lock_cmd = "${sync-lock-idle} lock";
          on_unlock_cmd = "${sync-lock-idle} unlock; ${toggle-dim} --reset";
        };
        listener = [
          {
            timeout = 30 * 9; # Dim after 4.5 minutes.
            on-timeout = "${toggle-dim}";
            on-resume = "${toggle-dim} --reset";
          }
          {
            timeout = 60 * 7; # Lock after 7 minutes.
            on-timeout = "${lock-command}";
          }
          {
            timeout = 60 * 60 * 5; # Hybrid sleep after 5 hours.
            on-timeout = "${systemctl} hybrid-sleep";
          }
        ];
      };
    };

    # This listener only exists while the compositor reports a locked session,
    # so its timeout starts at lock and restarts on activity.
    systemd.user.services.hyprlock-idle = {
      Unit = {
        Description = "Turn displays off after inactivity on the lock screen";
        After = ["hypridle.service" "hyprland-session.target"];
        BindsTo = ["hypridle.service"];
        PartOf = ["hypridle.service" "hyprland-session.target"];
      };
      Service = {
        ExecStart = "${lib.getExe pkgs.hypridle} --config ${lock-idle-config}";
        ExecStopPost = "-${hyprctl} dispatch dpms on";
        Restart = "on-failure";
      };
    };

    home.packages = with pkgs; [
      sway-audio-idle-inhibit
    ];

    systemd.user.services.sway-audio-idle-inhibit = {
      Unit = {
        Description = "sway-audio-idle-inhibit";
        After = "graphical-session.target";
        Wants = "graphical-session.target";
      };
      Install = {
        WantedBy = ["graphical-session.target"];
      };
      Service = {
        Type = "simple";
        ExecStart = "${lib.getExe' pkgs.sway-audio-idle-inhibit "sway-audio-idle-inhibit"}";
        Restart = "always";
      };
    };
  };
}
