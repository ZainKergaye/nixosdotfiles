{
  pkgs,
  config,
  lib,
  ...
}:
{
  config = lib.mkIf config.hyprland-hm-config.enable {
    wayland.windowManager.hyprland.settings.bind =
      let
        inherit (import ../lua.nix { inherit lib; }) bindWith modBind exec;
        command = exec (lib.getExe' pkgs.hyprlock "hyprlock");
      in
      [
        (bindWith { locked = true; } "switch:24ffa00" command)
        (bindWith { locked = true; } "switch:on:24ffa00" command)
        (modBind "CTRL + L" command)
      ];

    programs.hyprlock = {
      enable = true;
      package = pkgs.hyprlock;
      settings =
        let
          palette = config.colorScheme.palette;
          font = "jetBrainsMono Nerd Font Propo";
          widgetFont = "JetBrainsMono Nerd Font";
          widgetCommand = pkgs.writeShellScript "hyprlock-widget" ''
            exec ${lib.getExe pkgs.python3} ${./hyprlock/widgets.py} \
              ${palette.base02} ${palette.base0E} ${palette.base05} ${palette.base0A} ${palette.base08} "$@"
          '';
        in
        {
          auth = {
            "fingerprint:enabled" = true;
            "fingerprint:ready_message" = "Scan fingerprint";
            # libfprint's default temperature model takes about three times as
            # long to cool as to heat. Short cycles reduce thermal shutdowns
            # while limiting how long a scan is unavailable at the lock screen.
            "fingerprint:inactive_timeout" = 0;
            "fingerprint:scan_duration" = 15;
            "fingerprint:cooldown_duration" = 45;
            # An unknown error may indicate that the reader is already hot.
            "fingerprint:error_cooldown_duration" = 240;
            # Retry a reader that is still reconnecting after suspend.
            "fingerprint:reconnect_delay" = 2;
          };

          animations = [
            "fade, 1, 3, linear"
          ];

          general = {
            hide_cursor = false;
            ignore_empty_input = true;
          };

          background = [
            {
              path = "screenshot";
              blur_passes = 1;
              blur_size = 5;
            }
          ];

          shape = [
            {
              # Weather card
              size = "350, 175";
              color = "rgba(${palette.base00}ee)";
              rounding = 10;
              border_size = 2;
              border_color = "rgb(${palette.base0E})";
              position = "55, -55";
              halign = "left";
              valign = "top";
            }
            {
              # Battery card
              size = "350, 145";
              color = "rgba(${palette.base00}ee)";
              rounding = 10;
              border_size = 2;
              border_color = "rgb(${palette.base0E})";
              position = "-55, -55";
              halign = "right";
              valign = "top";
            }
            {
              # Contribution graph card
              size = "370, 220";
              color = "rgba(${palette.base00}ee)";
              rounding = 10;
              border_size = 2;
              border_color = "rgb(${palette.base0E})";
              position = "-55, 55";
              halign = "right";
              valign = "bottom";
            }
          ];

          input-field = [
            {
              monitor = "";
              size = "300, 50";
              outline_thickness = 2;
              dots_size = 0.2;
              dots_spacing = 0.2;
              dots_center = true;
              outer_color = "rgb(${palette.base0E})";
              inner_color = "rgb(${palette.base01})";
              font_color = "rgb(${palette.base05})";
              fade_on_empty = false;
              # Hyprlang uses ## for a literal #, including inside strings.
              placeholder_text = ''<span foreground="##${palette.base05}"> </span>'';
              hide_input = false;
              check_color = "rgb(${palette.base0D})";
              fail_color = "rgb(${palette.base08})";
              fail_text = "<i>$FAIL <b>($ATTEMPTS)</b></i>";
              position = "0, -260";
              halign = "center";
              valign = "center";
            }
          ];
          label = [
            {
              # Native fingerprint status and retry instructions
              monitor = "";
              text = "$FPRINTPROMPT";
              color = "rgb(${palette.base04})";
              font_size = 13;
              font_family = widgetFont;
              position = "0, -305";
              halign = "center";
              valign = "center";
            }
            {
              # Time
              monitor = "";
              text = "$TIME12";
              color = "rgb(${palette.base05})";
              font_size = 120;
              font_family = font;
              position = "0, -245";
              halign = "center";
              valign = "top";
            }
            {
              # Date
              monitor = "";
              text = ''cmd[update:43200000] date +"%A, %d %B %Y"'';
              color = "rgb(${palette.base05})";
              font_size = 25;
              font_family = font;
              position = "0, -470";
              halign = "center";
              valign = "top";
            }
            {
              # Cached weather from the desktop HUD
              monitor = "";
              text = "cmd[update:60000] ${widgetCommand} weather";
              color = "rgb(${palette.base05})";
              font_size = 14;
              font_family = widgetFont;
              text_align = "left";
              position = "75, -75";
              halign = "left";
              valign = "top";
              zindex = 1;
            }
            {
              # Weighted average of the system batteries
              monitor = "";
              text = "cmd[update:30000] ${widgetCommand} battery";
              color = "rgb(${palette.base05})";
              font_size = 14;
              font_family = widgetFont;
              text_align = "right";
              position = "-75, -75";
              halign = "right";
              valign = "top";
              zindex = 1;
            }
            {
              # Cached 16-week contribution graph from the desktop HUD
              monitor = "";
              text = "cmd[update:60000] ${widgetCommand} github";
              color = "rgb(${palette.base05})";
              font_size = 12;
              font_family = widgetFont;
              text_align = "left";
              position = "-75, 75";
              halign = "right";
              valign = "bottom";
              zindex = 1;
            }
          ];
        };
    };
  };
}
