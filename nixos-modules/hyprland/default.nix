# Hyprland config imported into configuration
{
  pkgs,
  lib,
  inputs,
  config,
  ...
}: {
  options.hyprland-config = {
    enable = lib.options.mkEnableOption "Enable Hyprland config";
  };

  config = lib.mkIf config.hyprland-config.enable {
    # Backport fingerprint recovery and an inactivity timeout to Hyprlock 0.9.7.
    # Keep this in the shared package set so all lock entry points use it.
    nixpkgs.overlays = [
      (_final: prev: {
        hyprlock = prev.hyprlock.overrideAttrs (old: {
          patches = (old.patches or []) ++ [./patches/hyprlock-fingerprint.patch];
        });
      })
    ];

    environment.pathsToLink = [
      "/share/applications"
      "/share/xdg-desktop-portal"
    ];
    environment.sessionVariables = {
      NIXOS_OZONE_WL = "1";
      QT_STYLE_OVERRIDE = "adwaita-dark";
    };

    qt = {
      enable = true;
      style = "adwaita-dark";
    };

    environment.etc = {
      "xdg/qt5ct/qt5ct.conf".text = ''
        [Appearance]
        style=adwaita-dark
      '';
      "xdg/qt6ct/qt6ct.conf".text = ''
        [Appearance]
        style=adwaita-dark
      '';
    };

    services.udev.packages = [pkgs.swayosd];

    systemd.services.swayosd-libinput-backend = {
      description = "SwayOSD LibInput backend for listening to certain keys like CapsLock, ScrollLock, VolumeUp, etc.";
      documentation = ["https://github.com/ErikReider/SwayOSD"];
      wantedBy = ["graphical.target"];
      partOf = ["graphical.target"];
      after = ["graphical.target"];

      serviceConfig = {
        Type = "dbus";
        BusName = "org.erikreider.swayosd";
        ExecStart = "${pkgs.swayosd}/bin/swayosd-libinput-backend";
        Restart = "on-failure";
      };
    };

    environment.systemPackages = with pkgs; [
      # Status bar
      waybar

      # Notifications
      dunst
      libnotify

      # Wallpaper
      awww # Backend

      # Network
      networkmanagerapplet
      networkmanager_dmenu

      # A/V helper
      wireplumber
      xwayland
      wayland-scanner
      hyprwayland-scanner
      swayosd

      # Theme
      glib
      adwaita-icon-theme
      adwaita-qt

      # Locking / Sleeping
      hyprlock

      # Screenshots
      hyprshot
      grim
      slurp

      xwayland
    ];

    xdg.portal = {
      enable = true;
      extraPortals = with pkgs;
        lib.mkForce [
          xdg-desktop-portal-gtk
          xdg-desktop-portal-wlr
          xdg-desktop-portal-gnome
          inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland
        ];
    };

    services.libinput.enable = true;

    programs.hyprland = {
      enable = true;
      package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
      # The unstable portal is already added to `xdg.portal.extraPortals` above.
      # Disable the module's legacy `hyprland` argument override: current XDPH
      # takes `hyprlang` instead.
      portalPackage = null;
      xwayland.enable = true;
    };
  };
}
