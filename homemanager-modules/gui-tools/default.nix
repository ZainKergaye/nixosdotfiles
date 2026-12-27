{
  pkgs,
  lib,
  config,
  headless,
  inputs,
  ...
}:
let
  paradev = inputs.paradev-nix.packages.${pkgs.stdenv.hostPlatform.system}.default;
  # Electron 44 traps during startup if this is absent for a Nix-store-owned executable.
  paradevWithSandboxPath = pkgs.symlinkJoin {
    name = "paradev-${paradev.version}-sandbox-path";
    paths = [ paradev ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/paradev" --set-default CHROME_DEVEL_SANDBOX "${paradev}/lib/paradev/chrome-sandbox"
    '';
  };
in
{
  imports = [
    ./alacritty.nix
    ./kitty.nix
    #./quartus.nix
    # both are disabled if headless variable is set
    ./hyprland
  ];

  hyprland-hm-config.enable = lib.mkIf (!headless) true;

  home.packages =
    with pkgs;
    lib.mkIf (!headless) [
      vesktop
      prusa-slicer
      qbittorrent
      pear-desktop
      libreoffice
      inkscape
      p3x-onenote
      ungoogled-chromium
      zoom-us
      freecad
      bambu-studio
      mission-planner
      zotero

      # games
      hmcl

      #skewl
      kicad
      paradevWithSandboxPath
      codex
      claude-code
      claude-monitor
    ];

  xdg = {
    mime.enable = true;
    mimeApps = {
      enable = true;
      defaultApplications =
        let
          browser = "chromium-browser.desktop";
          image = "org.gnome.Loupe.desktop";
        in
        {
          "x-scheme-handler/http" = browser;
          "x-scheme-handler/https" = browser;
          "x-scheme-handler/about" = browser;
          "x-scheme-handler/unknown" = browser;
          "text/html" = browser;
          "image/png" = image;
          "image/gif" = image;
          "image/webp" = image;
          "image/svg+xml" = image;
          "image/jpeg" = image;
          "application/pdf" = "org.gnome.Evince.desktop";
          "inode/directory" = "org.gnome.Nautilus.desktop";
          "video/mp4" = "vlc.desktop";
          "video/x-matroska" = "vlc.desktop";
          "video/webm" = "vlc.desktop";
          "video/x-msvideo" = "vlc.desktop";
          "x-scheme-handler/discord" = "vesktop.desktop";
        };
    };
  };
}
