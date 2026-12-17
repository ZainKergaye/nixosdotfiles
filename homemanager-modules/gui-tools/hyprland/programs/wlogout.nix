{
  config,
  pkgs,
  lib,
  ...
}: let
  palette = config.colorScheme.palette;
in {
  config = lib.mkIf config.hyprland-hm-config.enable {
    wayland.windowManager.hyprland.settings.layer_rule = [
      {
        match.namespace = "^logout_dialog$";
        animation = "popin 50%";
      }
    ];

    programs.wlogout = {
      enable = true;
      layout = [
        {
          label = "shutdown";
          action = "systemctl poweroff";
          text = "Shutdown";
          keybind = "s";
        }
        {
          label = "reboot";
          action = "systemctl reboot";
          text = "Reboot";
          keybind = "r";
        }
        {
          label = "lock";
          action = "${pkgs.hyprlock}/bin/hyprlock";
          text = "Lock";
          keybind = "l";
        }
        {
          label = "hibernate";
          action = "systemctl hibernate";
          text = "Hibernate";
          keybind = "h";
        }
        {
          label = "logout";
          action = "killall -9 Hyprland sleep 2";
          text = "Exit";
          keybind = "e";
        }
        {
          label = "suspend";
          action = "systemctl suspend";
          text = "Suspend";
          keybind = "u";
        }
      ];

      style = ''
        * {
          font-family: IBM Plex Mono;
          background-image: none;
          transition: 120ms;
        }

        window {
          background-color: transparent;
        }

        button {
          color: #${palette.base05};
          font-size: 20px;
          background-color: #${palette.base00};
          background-repeat: no-repeat;
          background-position: center;
          background-size: 25%;
          border: 2px solid #${palette.base0E};
          border-radius: 10px;
          margin: 10px;
        }

        button:hover, button:focus, button:active {
          background-color: #${palette.base02};
          border-color: #${palette.base0D};
        }

        #lock { background-image: image(url("icons/lock.png")); }
        #logout { background-image: image(url("icons/logout.png")); }
        #suspend { background-image: image(url("icons/suspend.png")); }
        #hibernate { background-image: image(url("icons/hibernate.png")); }
        #shutdown { background-image: image(url("icons/shutdown.png")); }
        #reboot { background-image: image(url("icons/reboot.png")); }
      '';

    };

    xdg.configFile."wlogout/icons" = {
      recursive = false;
      source = ../../../../media/icons;
    };
  };
}
