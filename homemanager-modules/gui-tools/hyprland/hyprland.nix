# Hyprland settings remain Nix data; Home Manager generates hyprland.lua.
{
  hyprlandPackage,
  lib,
  config,
  ...
}:
let
  authBorderColor = "rgb(${config.colorScheme.palette.base09})";
  fileChooser = {
    float = true;
    center = true;
    # Scale with small screens, but stay a sensible size on the ultrawide.
    size = "min(monitor_w*0.55,1100) min(monitor_h*0.70,800)";
    border_color = "rgb(${config.colorScheme.palette.base0C})";
  };
  # Installed applications that can open their own file dialogs instead of using the portal.
  fileChooserApps = lib.concatStringsSep "|" [
    "xdg-desktop-portal-gtk"
    "chromium-browser"
    "superset"
    "vesktop"
    "zoom"
    "zotero"
    "vlc"
    "org[.]gnome[.](Evince|Loupe)"
    "org[.]inkscape[.]Inkscape"
    "(libreoffice|soffice).*"
    "prusa-?slicer"
    "bambu-?studio"
    "(org[.]freecad[.])?freecad"
    "(org[.]kicad[.])?(kicad|eeschema|pcbnew|gerbview|bitmap2component|pcb_?calculator)"
    "(org[.]qbittorrent[.])?qbittorrent"
    "p3x-onenote"
    "mission-?planner"
  ];
  # Zoom's desktop file declares "zoom". Tolerate a longer name or trailing space too.
  zoomClass = "^[Zz]oom( Workplace)? ?$";
in
{
  imports = [
    ./hyprbinds.nix
    ./colors.nix
    ./programs
    ./scripts
  ];
  options.hyprland-hm-config = {
    enable = lib.mkEnableOption "Hyprland Home Manager configuration";
    startupCommands = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Commands run once when Hyprland starts, rather than on config reload.";
    };
  };
  config = lib.mkIf config.hyprland-hm-config.enable {
    wayland.windowManager.hyprland = {
      enable = true;
      package = hyprlandPackage;
      # NixOS provides the portal from the matching Hyprland input.  Avoid Home
      # Manager's legacy `hyprland` argument override, which unstable XDPH no
      # longer accepts.
      portalPackage = null;
      configType = "lua";
      xwayland.enable = true;
      settings = {
        mod._var = "SUPER";
        config = {
          general = {
            gaps_in = 5;
            gaps_out = 10;
            border_size = 2;
            resize_on_border = true;
            layout = "dwindle";
          };
          input = {
            accel_profile = "custom 0.2144477506 0.000 0.307 0.615 1.077 1.539 2.002 2.505 3.208 3.910 4.613 5.315 6.018 6.720 7.423 8.125 8.828 9.530 10.233 10.935 12.387";
            touchpad = {
              natural_scroll = true;
              tap_to_click = true;
              clickfinger_behavior = true;
              scroll_factor = 0.3;
            };
          };
          misc.key_press_enables_dpms = true;
          # Follow activation requests, such as opening a link in the browser.
          misc.focus_on_activate = true;
          dwindle.preserve_split = true;
          dwindle.force_split = 2;
          animations.enabled = true;
        };
        env = [
          {
            _args = [
              "XCURSOR_SIZE"
              "14"
            ];
          }
          {
            _args = [
              "HYPRCURSOR_SIZE"
              "14"
            ];
          }
          {
            _args = [
              "natural_scroll"
              "true"
            ];
          }
          {
            _args = [
              "QT_QPA_PLATFORMTHEME"
              "qt6ct"
            ];
          }
          {
            _args = [
              "force_default_wallpaper"
              "1"
            ];
          }
        ];
        gesture = {
          fingers = 3;
          direction = "horizontal";
          action = "workspace";
        };
        monitor = [
          {
            output = "";
            mode = "preferred";
            position = "auto";
            scale = 1;
          }
          {
            output = "desc:LG Display 0x0521";
            mode = "1920x1080@60.02";
            position = "0x0";
            scale = 1;
          }
          {
            output = "desc:Acer Technologies VG270 TEGAA003851S";
            mode = "1920x1080@74.97";
            position = "-1920x0";
            scale = 1;
          }
          {
            output = "desc:Samsung Electric Company S34J55x H4LNB01778";
            mode = "3440x1440@74.98";
            position = "-760x-1440";
            scale = 1;
          }
          {
            output = "desc:Dell Inc. DELL U3415W PXF7986G10HL";
            mode = "preferred";
            position = "auto-up";
            scale = 1;
          }
          {
            output = "desc:Ancor Communications Inc VS278 J9LMQS077400";
            mode = "preferred";
            position = "auto-up";
            scale = 1;
          }
          {
            output = "desc:Sharp Corporation SHARP HDMI";
            mode = "preferred";
            position = "auto-up";
            scale = 1;
            mirror = "eDP-1";
          }
        ];
        curve = [
          {
            _args = [
              "winIn"
              {
                type = "bezier";
                points = [
                  [
                    0.1
                    1.0
                  ]
                  [
                    0.1
                    1.0
                  ]
                ];
              }
            ];
          }
          {
            _args = [
              "winOut"
              {
                type = "bezier";
                points = [
                  [
                    0.1
                    1.0
                  ]
                  [
                    0.1
                    1.0
                  ]
                ];
              }
            ];
          }
          {
            _args = [
              "smoothOut"
              {
                type = "bezier";
                points = [
                  [
                    0.5
                    0
                  ]
                  [
                    0.99
                    0.99
                  ]
                ];
              }
            ];
          }
          {
            _args = [
              "layerOut"
              {
                type = "bezier";
                points = [
                  [
                    0.23
                    1
                  ]
                  [
                    0.32
                    1
                  ]
                ];
              }
            ];
          }
        ];

        animation = [
          {
            leaf = "windowsIn";
            enabled = true;
            speed = 7;
            bezier = "winIn";
            style = "slide popin";
          }
          {
            leaf = "windowsOut";
            enabled = true;
            speed = 3;
            bezier = "smoothOut";
            style = "slide";
          }
          {
            leaf = "windowsMove";
            enabled = true;
            speed = 7;
            bezier = "winIn";
            style = "slide";
          }
          {
            leaf = "workspacesIn";
            enabled = true;
            speed = 8;
            bezier = "winIn";
            style = "slide";
          }
          {
            leaf = "workspacesOut";
            enabled = true;
            speed = 8;
            bezier = "winOut";
            style = "slide";
          }
          {
            leaf = "layersIn";
            enabled = true;
            speed = 2.2;
            bezier = "winIn";
            style = "slide";
          }
          {
            leaf = "layersOut";
            enabled = true;
            speed = 2;
            bezier = "layerOut";
            style = "popin 50%";
          }
          {
            leaf = "fadeLayersIn";
            enabled = true;
            speed = 1.5;
            bezier = "winIn";
          }
          {
            leaf = "fadeLayersOut";
            enabled = true;
            speed = 2;
            bezier = "layerOut";
          }
        ];

        window_rule = [
          {
            match.tag = "op100";
            opacity = "1 1";
          }
          {
            match.tag = "op80";
            opacity = "0.8 0.8";
          }
          {
            match.tag = "op60";
            opacity = "0.6 0.6";
          }
          (fileChooser // {
            name = "file-chooser-portal";
            match.class = "^hyprland-file-picker$";
          })
          # Applications that bypass the portal use their own window class.
          (fileChooser // {
            name = "file-chooser";
            match.class = "^(?i:${fileChooserApps})$";
            match.initial_title = "^(Open( Files?)?|Save( File)?( As)?|File Upload|Upload Files?|Choose Files?( to Upload)?|Select Files?( to Upload)?|Enter name of file to save to)(…|[.]{3})?$";
          })
          {
            # The phone and its toolbar share this class. Let the emulator size and position them.
            # Match class, not initial_class, which is set too late to stop a tile-sized first configure.
            name = "android-emulator";
            match.class = "^Emulator$";
            float = true;
          }
          {
            # Meeting controls stay reachable from every workspace.
            name = "zoom-controls";
            match.class = zoomClass;
            match.title = "^(annotate_toolbar|as_toolbar|zoom_linux_float_video_window)$";
            float = true;
            pin = true;
          }
          {
            # This overlay covers the shared screen, so keep it on the workspace being shared.
            name = "zoom-annotation";
            match.class = zoomClass;
            match.title = "^Annotation - Zoom$";
            float = true;
            no_blur = true;
            opaque = true;
          }
          {
            name = "screen-share-picker";
            match.title = "^Select what to share$";
            center = true;
            float = true;
          }
          {
            name = "picture-in-picture";
            match.title = "^[Pp]icture[- ]in[- ][Pp]icture$";
            float = true;
            keep_aspect_ratio = true;
            move = "monitor_w-window_w-20 monitor_h-window_h-20";
          }
          {
            # Opened from Waybar for a quick look, so leave the tiles alone.
            name = "volume-mixer";
            match.class = "^com[.]saivert[.]pwvucontrol$";
            center = true;
            float = true;
            size = "min(monitor_w*0.50,900) min(monitor_h*0.60,650)";
          }
          {
            name = "system-info";
            match.class = "^hyprsysteminfo$";
            center = true;
            float = true;
          }
          {
            name = "bluetooth-manager";
            match.class = "^([.]?blueman-manager(-wrapped)?|org[.]blueman[.]Manager)$";
            center = true;
            float = true;
          }
          {
            # U of U SSO and Duo. The helper's own 500x500 window is too small for them.
            name = "vpn-sign-in";
            match.class = "^[.]*gp-saml-gui(-wrapped)*$";
            border_color = authBorderColor;
            center = true;
            float = true;
            size = "min(monitor_w*0.60,800) min(monitor_h*0.80,850)";
          }
          {
            match.class = "^nm-connection-editor$";
            float = true;
            center = true;
          }
          {
            name = "auth-pinentry";
            match.class = "^(org[.]gnupg[.]pinentry-qt|[.]?pinentry-qt(-wrapped)?)$";
            border_color = authBorderColor;
            dim_around = true;
            stay_focused = true;
          }
          {
            # Polkit and common graphical passphrase helpers only show authentication dialogs.
            name = "auth-agents";
            match.class = "^(hyprpolkitagent|pinentry-gtk-2|pinentry-gnome3|[Ss]sh-askpass|org[.]gnome[.]keyring[.]SystemPrompter)$";
            border_color = authBorderColor;
            float = true;
            center = true;
            dim_around = true;
            stay_focused = true;
          }
          {
            # NetworkManager's Wi-Fi, wired 802.1X and mobile credential dialogs.
            name = "auth-network";
            match.title = "^(Wi-Fi Network Authentication Required|Connect to Hidden Wi-Fi Network|Create New Wi-Fi Network|802[.]1X authentication|Mobile broadband network password|SIM (PIN|PUK) unlock required)$";
            border_color = authBorderColor;
            float = true;
            center = true;
            dim_around = true;
          }
          {
            # VPN plugins can choose their own password-dialog title.
            name = "auth-vpn";
            match.class = "^([.]?nm-applet(-wrapped)?|org[.]freedesktop[.]network-manager-applet)$";
            match.title = ".*([Aa]uthentication|[Pp]assword|[Pp]assphrase|[Pp][Ii][Nn]|[Pp][Uu][Kk]|[Ss]ecret).*";
            border_color = authBorderColor;
            float = true;
            center = true;
            dim_around = true;
          }
        ];
      };
      extraConfig = ''
        hl.on("hyprland.start", function()
        ${
          lib.concatMapStrings (
            command: "  hl.exec_cmd(${builtins.toJSON command})\n"
          ) config.hyprland-hm-config.startupCommands
        }end)
      '';
    };
    hyprland-hm-config.startupCommands = [
      "nm-applet"
      "blueman-applet"
      "awww-daemon"
    ];
  };
}
