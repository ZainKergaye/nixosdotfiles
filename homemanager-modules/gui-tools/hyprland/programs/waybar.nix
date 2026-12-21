{
  config,
  lib,
  pkgs,
  hostName ? null,
  osConfig ? { },
  ...
}:
let
  palette = config.colorScheme.palette;
  wireguardManualStop = pkgs.writeShellApplication {
    name = "wireguard-wg0-manual-stop";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gnugrep
      gnused
      iproute2
      iptables
      openresolv
      systemd
      wireguard-tools
    ];
    text = ''
      vpn_dir=$(mktemp -d)
      trap 'rm -f -- "$vpn_dir/wg0.conf"; rmdir -- "$vpn_dir"' EXIT
      ln -s -- ${lib.escapeShellArg osConfig.sops.secrets."wireguard/thinkpad".path} "$vpn_dir/wg0.conf"
      wg-quick down "$vpn_dir/wg0.conf"
    '';
  };
  wireguardToggle = pkgs.writeShellApplication {
    name = "wireguard-waybar-toggle";
    runtimeInputs = with pkgs; [
      iproute2
      jq
      libnotify
      procps
      systemd
      util-linux
    ];
    text = ''
      service=wg-quick-wg0.service

      interface_exists() {
        ip link show dev wg0 >/dev/null 2>&1
      }

      refresh_waybar() {
        pkill -RTMIN+9 -x waybar 2>/dev/null || true
      }

      status() {
        local load_state state class tooltip
        load_state=$(systemctl show --value --property=LoadState "$service" 2>/dev/null || true)
        state=$(systemctl show --value --property=ActiveState "$service" 2>/dev/null || true)

        if [ "$load_state" != loaded ]; then
          class=error
          tooltip="WireGuard service unavailable"
        elif [ "$state" = activating ] || [ "$state" = deactivating ] || [ "$state" = reloading ]; then
          class=pending
          tooltip="WireGuard tunnel is changing state"
        elif [ "$state" = active ] && interface_exists; then
          class=activated
          tooltip=$'WireGuard tunnel is up\nClick to stop'
        elif [ "$state" = active ]; then
          class=error
          tooltip=$'WireGuard service is active, but wg0 is missing\nClick to stop the service'
        elif interface_exists; then
          class=manual
          tooltip=$'WireGuard tunnel is up outside the service\nClick to stop'
        elif [ "$state" = failed ]; then
          class=error
          tooltip=$'WireGuard service failed\nClick to retry'
        elif [ "$state" = inactive ]; then
          class=deactivated
          tooltip=$'WireGuard tunnel is down\nClick to start'
        else
          class=error
          tooltip="WireGuard service state is unavailable"
        fi

        jq -cn --arg class "$class" --arg tooltip "$tooltip" \
          '{text: "", alt: $class, class: $class, tooltip: $tooltip}'
      }

      toggle() {
        local state
        exec 9>"''${XDG_RUNTIME_DIR:-/tmp}/wireguard-wg0-toggle-$UID.lock"
        flock -n 9 || exit 0
        trap refresh_waybar EXIT
        state=$(systemctl show --value --property=ActiveState "$service" 2>/dev/null || true)

        if [ "$state" = activating ] || [ "$state" = deactivating ] || [ "$state" = reloading ]; then
          notify-send "WireGuard" "The VPN is already changing state." || true
        elif [ "$state" = active ]; then
          if ! env -u SHELL /run/wrappers/bin/pkexec ${lib.getExe' pkgs.systemd "systemctl"} stop "$service"; then
            notify-send -u critical "WireGuard" "Could not stop the VPN service. Check its systemd status." || true
          fi
        elif interface_exists; then
          if ! env -u SHELL /run/wrappers/bin/pkexec ${lib.getExe wireguardManualStop}; then
            notify-send -u critical "WireGuard" "Could not stop the manually started VPN." || true
          fi
        elif ! env -u SHELL /run/wrappers/bin/pkexec ${lib.getExe' pkgs.systemd "systemctl"} start "$service"; then
          notify-send -u critical "WireGuard" "Could not start the VPN service. Check its systemd status." || true
        fi
      }

      case "''${1:-status}" in
        status) status ;;
        toggle) toggle ;;
        *) echo "usage: wireguard-waybar-toggle [status|toggle]" >&2; exit 2 ;;
      esac
    '';
  };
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
    home.packages = lib.optionals (hostName == "thinkpad") [ wireguardToggle ];

    systemd.user.services.waybar = {
      Unit = {
        Description = "Waybar";
        After = "graphical-session.target";
        Wants = "graphical-session.target";
        X-Restart-Triggers = [
          "${config.xdg.configFile."waybar/config".source}"
          "${config.xdg.configFile."waybar/style.css".source}"
        ];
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

        #custom-vpn {
          min-height: 0;
          padding: 2px 10px;
          border-radius: 8px;
          margin: 4px 4px;
          background-color: #${palette.base01};
        }
        #custom-vpn.activated { color: #${palette.base0B}; }
        #custom-vpn.deactivated, #custom-vpn.error { color: #${palette.base0F}; }
        #custom-vpn.pending, #custom-vpn.manual { color: #${palette.base0A}; }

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
          ] ++ lib.optionals (hostName == "thinkpad") [ "custom/vpn" ];
          orientation = "horizontal";
        };

        "custom/vpn" = lib.mkIf (hostName == "thinkpad") {
          exec = "${lib.getExe wireguardToggle} status";
          on-click = "${lib.getExe wireguardToggle} toggle";
          return-type = "json";
          format = "{icon}";
          "format-icons" = {
            activated = "󰌾";
            deactivated = "󰌿";
            pending = "󰌾";
            manual = "󰌾";
            error = "󰌿";
          };
          interval = 2;
          signal = 9;
        };
      };
    };
  };
}
