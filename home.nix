{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./homemanager-modules
    ./variables.nix
    inputs.nix-colors.homeManagerModules.default
    inputs.sops-nix.homeManagerModules.sops
  ];

  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  home.username = config.variables.username;
  home.homeDirectory = lib.mkDefault "/home/${config.variables.username}";

  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "26.05"; # Please read the comment before changing.

  # home.useGlobalPkgs = true;
  # home.useUserPackages = true;

  programs = {
    btop = {
      enable = true;
      settings = {
        theme_background = false;
        vim_keys = true;
      };
    };

    alacritty.enable = true;
  };

  colorScheme = inputs.nix-colors.colorSchemes.catppuccin-macchiato;

  home.sessionVariables = {
    EDITOR = config.variables.editor;
  };

  sops = {
    age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
    defaultSopsFile = ./secrets/credentials.yaml;
    secrets = {
      "ssh/id_ed25519" = {
        key = "ssh_id_ed25519";
        path = "${config.home.homeDirectory}/.ssh/id_ed25519";
        mode = "0400";
      };
      "ssh/merge_key" = {
        key = "ssh_merge_key";
        path = "${config.home.homeDirectory}/.ssh/merge_key";
        mode = "0400";
      };
      "ssh/merge_key-cert.pub" = {
        key = "ssh_merge_key_cert";
        path = "${config.home.homeDirectory}/.ssh/merge_key-cert.pub";
        mode = "0400";
      };
      gpg-secret-key = {
        key = "gpg_secret_key";
        mode = "0400";
      };
      gpg-ownertrust = {
        key = "gpg_ownertrust";
        mode = "0400";
      };
      gpg-revocation-cert = {
        key = "gpg_revocation_cert";
        path = "${config.home.homeDirectory}/.gnupg/openpgp-revocs.d/26DCF307C8C69A57ADC6B4CA6F42A182505C7EC1.rev";
        mode = "0400";
      };
    };
  };

  systemd.user.services.sops-import-gpg-key = {
    Unit = {
      Description = "Import the SOPS-managed GPG secret key";
      Requires = [ "sops-nix.service" ];
      After = [ "sops-nix.service" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${pkgs.gnupg}/bin/gpg --batch --import ${config.sops.secrets.gpg-secret-key.path}";
      ExecStartPost = "${pkgs.gnupg}/bin/gpg --import-ownertrust ${config.sops.secrets.gpg-ownertrust.path}";
    };
    Install.WantedBy = [ "default.target" ];
  };

  programs.home-manager.enable = true;
}
