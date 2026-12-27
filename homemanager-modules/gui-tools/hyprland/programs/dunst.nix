{
  config,
  lib,
  pkgs,
  hyprlandPackage,
  ...
}: let
  palette = config.colorScheme.palette;
  inherit (import ../lua.nix { inherit lib; }) bindWith exec;

  # Touched by pass-through middle/right-click binds so notify-focus can tell a
  # dismissal apart from a left click on notifications without actions (dunst
  # reports both as "dismissed by user").
  dismissMarker = "\${XDG_RUNTIME_DIR}/notify-focus-dismiss";
  touchDismissMarker = button:
    bindWith {non_consuming = true;} button
    (exec "${pkgs.coreutils}/bin/touch ${dismissMarker}");
  python = pkgs.python3.withPackages (ps: [ps.jeepney]);
in {
  config = lib.mkIf config.hyprland-hm-config.enable {
    services.dunst = {
      enable = true;
      settings = {
        global = {
          width = 300;
          height = 300;

          corner_radius = 10;
          progress_bar_corner_radius = 5;

          offset = "5x15";
          origin = "top-right";

          frame_color = "#${palette.base0E}";
          frame_width = 2;

          separator_height = 6;
          horizontal_padding = 8;
          padding = 10;
          gap_size = 6;
          separator_color = "frame";
          alignment = "left";
          vertical_alignment = "center";

          font = "IBM Plex Mono 10";

          idle_threshold = "10m";

          enable_recursive_icon_lookup = true;
          icon_theme = "Papirus-Dark, Papirus, Adwaita";
          icon_position = "right";

          # Left click opens whatever sent the notification: dunst invokes its
          # default action and notify-focus raises the sender's window.
          # Right click dismisses one, middle click dismisses all.
          mouse_left_click = "do_action, close_current";
          mouse_middle_click = "close_all";
          mouse_right_click = "close_current";
        };

        urgency_low = {
          background = "#${palette.base00}";
          foreground = "#${palette.base05}";
          frame_color = "#${palette.base0E}";
          timeout = 5;
        };

        urgency_normal = {
          background = "#${palette.base00}";
          foreground = "#${palette.base05}";
          frame_color = "#${palette.base0E}";
          timeout = 10;
        };

        urgency_critical = {
          background = "#${palette.base00}";
          foreground = "#${palette.base05}";
          frame_color = "#${palette.base08}";
          timeout = 10;
        };
      };
    };

    systemd.user.services.notify-focus = {
      Unit = {
        Description = "Focus the sender of a clicked notification";
        After = ["graphical-session.target"];
        PartOf = ["graphical-session.target"];
      };
      Install.WantedBy = ["graphical-session.target"];
      Service = {
        ExecStart = lib.concatStringsSep " " [
          (lib.getExe python)
          "${./dunst/notify-focus.py}"
          "--hyprctl ${lib.getExe' hyprlandPackage "hyprctl"}"
          "--tmux ${lib.getExe pkgs.tmux}"
          "--marker %t/notify-focus-dismiss"
        ];
        Restart = "always";
        RestartSec = 2;
      };
    };

    wayland.windowManager.hyprland.settings.bind = [
      (touchDismissMarker "mouse:273")
      (touchDismissMarker "mouse:274")
    ];
  };
}
