{
  pkgs,
  lib,
  config,
  ...
}:
let
  palette = config.colorScheme.palette;
  anyrun-bin = lib.getExe' pkgs.anyrun "anyrun";
in
{
  config = lib.mkIf config.hyprland-hm-config.enable {
    systemd.user.services.anyrund = {
      Unit = {
        Description = "Anyrun";
        After = "graphical-session.target";
        Wants = "graphical-session.target";
      };
      Install = {
        WantedBy = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${anyrun-bin} daemon";
        Restart = "always";
      };
    };

    wayland.windowManager.hyprland.settings.bind =
      let
        inherit (import ../lua.nix { inherit lib; }) modBind exec;
      in
      [ (modBind "SPACE" (exec anyrun-bin)) ];

    programs.anyrun = {
      enable = true;
      config = {
        x = {
          fraction = 0.5;
        };
        y = {
          fraction = 0.3;
        };
        width = {
          fraction = 0.3;
        };
        hideIcons = false;
        ignoreExclusiveZones = false;
        layer = "overlay";
        hidePluginInfo = true;
        closeOnClick = true;
        showResultsImmediately = true;
        maxEntries = null;

        plugins = [
          "${pkgs.anyrun}/lib/libapplications.so"
          "${pkgs.anyrun}/lib/libwebsearch.so"
          "${pkgs.anyrun}/lib/libnix_run.so"
        ];
      };
      extraCss = ''
        window { background: transparent; }
        .main {
          background: #${palette.base00};
          border: 2px solid #${palette.base0E};
          border-radius: 10px;
          padding: 6px;
          color: #${palette.base05};
          font-family: IBM Plex Mono;
        }
        text {
          background: #${palette.base01};
          color: #${palette.base05};
          border-radius: 6px;
          padding: 5px;
        }
        .match { padding: 4px; border-radius: 6px; }
        .match:selected { background: #${palette.base02}; }
        .description { color: #${palette.base04}; }
      '';
      extraConfigFiles."websearch.ron".text = ''
        Config(
          prefix: ":? ",
          engines: [DuckDuckGo]
        )
      '';
      extraConfigFiles."nix-run.ron".text = ''
        Config(
          prefix: ":r ",
          allow_unfree: false,
          channel: "nixpkgs-unstable",
          max_entries: 5,
        )
      '';
    };
  };
}
