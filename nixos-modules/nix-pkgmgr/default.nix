{ lib, ... }: {
  nixpkgs.config.allowUnfreePredicate =
    pkg:
    builtins.elem (lib.getName pkg) [
      "quartus-prime-lite"
      "quartus-prime-lite-dark" # Look at quartus.nix
      "quartus-prime-lite-unwrapped"
      "zoom"
      "bambu-studio"
      "via"
      "steam"
      "steam-unwrapped"
      "firefox-esr-140-bin-unwrapped"
      "claude-code"
    ];
  nixpkgs.config.permittedInsecurePackages = [
    "firefox-esr-140-bin-unwrapped-140.17.0esr"
  ];
}
