{
  config,
  lib,
  pkgs,
  ...
}:
let
  palette = config.colorScheme.palette;
  waybarPackage = pkgs.waybar.overrideAttrs (_: {
    version = "0.16.0";
    src = pkgs.fetchFromGitHub {
      owner = "Alexays";
      repo = "Waybar";
      rev = "1b6b802";
      hash = "sha256-mHBaRnquV9tSt8FuaAU9/HG7B8gditQX6p3NgwiLmMY=";
    };
  });
in
{
  config = lib.mkIf config.hyprland-hm-config.enable {
    systemd.user.services.waybar = {
      Unit = {
        Description = "Waybar";
        After = "graphical-session.target";
        Wants = "graphical-session.target";
      };
      Install = {
        WantedBy = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${lib.getExe' waybarPackage "waybar"}";
        Restart = "always";
      };
    };

    programs.waybar = {
      enable = true;
      package = waybarPackage;

      systemd.enable = false;

      style = ''
        * {
          min-height: 0;
          font-family: "JetBrainsMono Nerd Font";
          font-size: 14px;
          font-weight: 500;
        }

        window#waybar {
          background: transparent;
        }

        window#waybar.hidden {
          opacity: 0.5;
        }

        .modules-left, .modules-center, .modules-right {
          background-color: alpha(#${palette.base00}, 0.94);
          border: none;
          border-radius: 10px;
          margin: 2px 4px 0;
          padding: 0 5px;
        }

        #workspaces button {
          all: initial;
          min-width: 20px;
          padding: 0;
          margin: 5px 2px;
          border-radius: 6px;
          color: #${palette.base0D};
        }

        #workspaces button:hover {
          background-color: #${palette.base02};
          color: #${palette.base05};
        }

        #workspaces button.active {
          background-color: #${palette.base0E};
          color: #${palette.base00};
        }

        #workspaces button.urgent {
          background-color: #${palette.base08};
          color: #${palette.base00};
        }

        #custom-logo, #clock, #privacy, #battery, #tray,
        #custom-power, #idle_inhibitor {
          padding: 0 8px;
          color: #${palette.base05};
        }

        #custom-logo { color: #${palette.base0D}; }
        #clock { color: #${palette.base05}; }
        #battery { color: #${palette.base05}; }
        #battery.warning { color: #${palette.base0A}; }
        #battery.critical:not(.charging) { color: #${palette.base08}; }
        #battery.charging { color: #${palette.base0B}; }
        #custom-power { color: #${palette.base08}; }
        #idle_inhibitor.activated { color: #${palette.base0A}; }
        #idle_inhibitor.deactivated { color: #${palette.base03}; }
        #privacy-item.screenshare { color: #${palette.base0F}; }
        #privacy-item.audio-in { color: #${palette.base0A}; }
        #privacy-item.location { color: #${palette.base0D}; }

        tooltip {
          background-color: #${palette.base00};
          color: #${palette.base05};
          border: 1px solid #${palette.base0E};
          border-radius: 10px;
        }
      '';

      settings.mainBar = {
        "on-sigusr1" = "show";
        "on-sigusr2" = "hide";
        layer = "top";
        position = "top";
        height = 28;
        spacing = 2;
        exclusive = true;
        "gtk-layer-shell" = true;
        passthrough = false;
        "fixed-center" = true;

        "modules-left" = [
          "custom/logo"
          "hyprland/workspaces"
        ];

        "modules-center" = [
          "clock#simpleclock"
          "privacy"
        ];

        "modules-right" = [
          "group/batteries"
          "tray"
          "group/poweroptions"
        ];

        "hyprland/workspaces".tooltip = false;

        tray = {
          "show-passive-items" = true;
          "icon-size" = 16;
          spacing = 10;
        };

        privacy = {
          icon-spacing = 4;
          icon-size = 0;
          transition-duration = 250;
          ignore-monitor = true;
          modules = [
            {
              type = "screenshare";
              #icon-name = "screen-privacy3";
              tooltip = true;
              tooltip-icon-size = 0;
            }
            {
              type = "audio-in";
              #icon-name = "dot";
              tooltip = true;
              tooltip-icon-size = 0;
            }
            {
              type = "location";
              #icon-name = "map-marker-small";
              tooltip = true;
              tooltip-icon-size = 0;
            }
          ];
        };

        "clock#simpleclock" = {
          tooltip = true;
          "tooltip-format" = "Click to open peaclock";
          format = "   {:%I:%M %p}";
          "on-click" = "${lib.getExe pkgs.kitty} ${lib.getExe pkgs.peaclock}";
        };

        clock = {
          format = "   {:L%a %d %b}";
          "tooltip-format" = "<big>{:%Y %B}</big>\n<tt><small>{calendar}</small></tt>";
        };

        cpu = {
          format = "  {usage}%";
          "on-click" = lib.getExe pkgs.btop;
          tooltip = true;
          interval = 1;
        };

        memory.format = "  {used:0.2f}G";

        pulseaudio = {
          format = "{icon}  {volume}%";
          "format-muted" = "  Muted";
          "format-icons" = {
            headphone = " ";
            "hands-free" = "󰂑";
            headset = "󰂑";
            phone = " ";
            portable = " ";
            car = " ";
            default = [
              " "
              " "
              " "
            ];
          };
          "on-click" = lib.getExe pkgs.pwvucontrol;
        };

        "custom/logo" = {
          format = " ";
          tooltip = false;
          "on-click" =
            "${lib.getExe pkgs.chromium} --new-window 'https://search.nixos.org/packages?channel=unstable&size=50&sort=relevance&type=packages&query=+'";
          "on-click-middle" = "${lib.getExe pkgs.kitty} --hold ${lib.getExe pkgs.fastfetch}";
          "on-click-right" = lib.getExe pkgs.hyprsysteminfo;
        };

        "custom/sep" = {
          format = "|";
          tooltip = false;
        };

        "custom/power" = {
          tooltip = false;
          "on-click" = lib.getExe (pkgs.writeShellApplication {
            name = "open-power-menu";
            runtimeInputs = [ config.wayland.windowManager.hyprland.package pkgs.jq pkgs.wlogout ];
            text = ''
              monitor=$(hyprctl monitors -j | jq -er '.[] | select(.focused) | if (.transform % 2) == 1 then [.height, .width, .scale] else [.width, .height, .scale] end | "\(.[0] / .[2] | floor) \(.[1] / .[2] | floor)"')
              read -r width height <<< "$monitor"
              horizontal=$(( (width > 560 ? width - 560 : 0) / 2 ))
              vertical=$(( (height > 300 ? height - 300 : 0) / 2 ))
              exec wlogout -p layer-shell -n -b 3 -L "$horizontal" -R "$horizontal" -T "$vertical" -B "$vertical"
            '';
          });
          format = "⏻ ";
        };

        network = {
          "format-wifi" = "   {essid}";
          "format-ethernet" = " ";
          "format-linked" = "{ifname} (No IP)  ";
          "format-disconnected" = "󰌙 ";
          tooltip = true;
          "tooltip-format" = "{ifname} {ipaddr}/{cidr} Up: {bandwidthUpBits} Down: {bandwidthDownBits}";
        };

        "battery#one" = {
          bat = "BAT0";
          interval = 60;
          states = {
            warning = 30;
            critical = 15;
          };
          format = "{capacity}%  {icon} ";
          "format-icons" = [
            ""
            ""
            ""
            ""
            ""
          ];
          "max-length" = 25;
          "tooltip-format" = "BAT0 {timeTo}";
        };

        "battery#two" = {
          bat = "BAT1";
          interval = 60;
          states = {
            warning = 30;
            critical = 15;
          };
          format = "{capacity}%  {icon} ";
          "format-icons" = [
            ""
            ""
            ""
            ""
            ""
          ];
          "max-length" = 25;
          "tooltip-format" = "BAT1 {timeTo}";
        };

        "battery#average" = {
          "weighted-average" = true;
          interval = 60;
          states = {
            warning = 30;
            critical = 15;
          };
          format = "{capacity}%  {icon} ";
          "format-icons" = [
            ""
            ""
            ""
            ""
            ""
          ];
          "max-length" = 25;
          "tooltip-format" = "BAT {timeTo}";
        };

        "group/batteries" = {
          drawer = {
            "transition-duration" = 500;
            "transition-left-to-right" = false;
          };
          modules = [
            "battery#average"
            "battery#one"
            "battery#two"
          ];
          orientation = "horizontal";
        };

        idle_inhibitor = {
          format = "{icon}";
          "format-icons" = {
            activated = "󰌵";
            deactivated = "󰌶";
          };
          "tooltip-format-activated" = "Idle inhibit: on\nClick to stop";
          "tooltip-format-deactivated" = "Idle inhibit: off\nClick to start";
        };

        "group/poweroptions" = {
          drawer = {
            "transition-duration" = 500;
            "transition-left-to-right" = false;
          };
          modules = [
            "custom/power"
            "idle_inhibitor"
          ];
          orientation = "horizontal";
        };
      };
    };
  };
}
