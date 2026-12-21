{
  config,
  pkgs,
  lib,
  ...
}: {
  users.users.${config.variables.username}.extraGroups = [
    "video"
    "dialout"
  ]; # disk for rpi-imager
  # Allow the logged-in video group to control the ThinkPad keyboard backlight.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="leds", KERNEL=="tpacpi::kbd_backlight", RUN+="${pkgs.coreutils}/bin/chgrp video /sys/class/leds/%k/brightness", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys/class/leds/%k/brightness"
  '';
  # user group dialout for rw to serial ports
  # vbox users for vbox to usb devices

  environment.systemPackages = with pkgs; [
    # Dev packages
    python3 # For calculator

    # General devtools
    git
    ccrypt
    unzip
    zip
    vlc
    mpv
    evince # PDF viewer
    nautilus # File manager
    loupe # Image viewer

    # System tools
    brightnessctl
    cachix
    gp-saml-gui
    screen
    file

    # User packages
    ungoogled-chromium
  ];

  programs.kdeconnect = {
    enable = true;
  };
}
