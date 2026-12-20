{
  pkgs,
  lib,
  config,
  ...
}:
let
  palette = config.colorScheme.palette;
in
{
  config = lib.mkIf config.hyprland-hm-config.enable {
    xdg.configFile."swayosd/config.toml".text = ''
      [server]
      # SwayOSD uses this file instead of merging it with the system config.
      min_brightness = 5
      keyboard_backlight = true
      duration = 1000
      show_percentage = true
    '';

    xdg.configFile."swayosd/style.css".text = ''
      window#osd {
        min-width: 300px;
        background: alpha(#${palette.base00}, 0.94);
        border: 2px solid #${palette.base0E};
        border-radius: 10px;
      }

      window#osd #container {
        margin: 12px 16px;
      }

      window#osd image {
        color: #${palette.base0E};
      }

      window#osd label {
        color: #${palette.base05};
        font-family: "JetBrainsMono Nerd Font";
        font-size: 14px;
        font-weight: 500;
      }

      window#osd progressbar,
      window#osd segmentedprogress {
        background: transparent;
        border: none;
        min-height: 8px;
      }

      window#osd trough,
      window#osd segment {
        background: #${palette.base02};
        border: none;
        border-radius: 999px;
        box-shadow: none;
        min-height: 8px;
      }

      window#osd progress,
      window#osd segment.active {
        background: #${palette.base0E};
        border: none;
        border-radius: 999px;
        box-shadow: none;
        min-height: 8px;
      }

      window#osd progress {
        min-width: 8px;
      }

      window#osd segment {
        margin-left: 8px;
      }

      window#osd segment:first-child {
        margin-left: 0;
      }

      window#osd progressbar:disabled,
      window#osd image:disabled {
        opacity: 0.5;
      }
    '';

    wayland.windowManager.hyprland.settings.layer_rule = [
      {
        match.namespace = "^swayosd$";
        animation = "popin 90%";
      }
    ];

    systemd.user.services.swayosd-server = {
      Unit = {
        Description = "swayosd-server";
        After = "graphical-session.target";
        Wants = "graphical-session.target";
        X-Restart-Triggers = [
          "${config.xdg.configFile."swayosd/config.toml".source}"
          "${config.xdg.configFile."swayosd/style.css".source}"
        ];
      };
      Install = {
        WantedBy = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${lib.getExe' pkgs.swayosd "swayosd-server"}";
        Restart = "always";
      };
    };

    wayland.windowManager.hyprland.settings.bind =
      let
        inherit (import ../lua.nix { inherit lib; }) bind bindRepeat;
        swayosd = lib.getExe' pkgs.swayosd "swayosd-client";
        command = args: ''
          function()
            local monitor = hl.get_active_monitor()
            local monitor_arg = ""
            if monitor and monitor.name then
              local name = monitor.name:gsub("'", "'\"'\"'")
              monitor_arg = " --monitor '" .. name .. "'"
            end
            hl.dispatch(hl.dsp.exec_cmd(${builtins.toJSON swayosd} .. monitor_arg .. ${builtins.toJSON " ${args}"}))
          end
        '';
      in
      [
        (bindRepeat "XF86AudioLowerVolume" (command "--output-volume lower"))
        (bindRepeat "XF86AudioRaiseVolume" (command "--output-volume raise"))
        (bindRepeat "XF86MonBrightnessUp" (command "--brightness raise"))
        (bindRepeat "XF86MonBrightnessDown" (command "--brightness lower"))
        (bind "XF86AudioMute" (command "--output-volume mute-toggle"))
        (bind "XF86AudioMicMute" (command "--input-volume mute-toggle"))
      ];
  };

  # udev and systemd config in ../hypr
}
