# Imported into home manager
{
  config,
  lib,
  headless,
  ...
}:
lib.mkIf (!headless) {
  programs.kitty = {
    enable = true;
    font = {
      name = "FiraCode Nerd Font";
      size = 14;
    };
    themeFile = "Elemental";
    settings = {
      background_opacity = "0.78";
      wayland_titlebar_color = "system";
      sync_to_monitor = "yes";
      disable_ligatures = "never";
      enable_audio_bell = "no";
      remember_window_size = "no";
    };
  };
}
