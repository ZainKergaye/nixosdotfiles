# NixOS dotfiles

![Desktop banner showing the clock and weather](./media/desktop-banner.png)

Personal NixOS and Home Manager configurations for a Hyprland laptop and a headless ASUS host, managed with flakes.

## Desktop

The ThinkPad configuration includes:

- **Hyprland** with Waybar, Anyrun, Hyprlock, Dunst, and SwayOSD.
- A **desktop HUD** with a clock, weather, GitHub contributions, and recent pull requests.
- A **lock screen** with weather, combined battery status, and a 16-week GitHub contribution graph.
- **Kitty**, Zsh, tmux, and a custom Nixvim configuration.
- **Waypaper Engine** for wallpapers, and a Catppuccin Macchiato palette through nix-colors.

The GitHub widget uses the account authenticated with `gh auth login`. Weather uses an approximate IP-based location.
The lock screen uses the desktop HUD's latest successful weather and contribution data, so those widgets can still show the last result while offline.
After 10 minutes of inactivity on the lock screen, the displays turn off; keyboard or pointer input wakes them again.
To use fingerprint unlock, enroll a finger for your account with `fprintd-enroll`.

### Current desktop

![Hyprland desktop with weather, clock, visualizer, and GitHub activity](./media/desktop.png)

Pull request details are hidden in the screenshot.

### Earlier previews

These screenshots show an earlier version of the desktop; the current bar, launcher, and widgets have since changed.

![Earlier desktop with terminal, visualizer, and music player](./media/screenshot.png)

![Earlier desktop with editor and browser](./media/screenshot_2.png)

## Hosts

| Host | Configuration |
| --- | --- |
| `thinkpad` | ThinkPad T480 desktop with Hyprland |
| `asus` | Headless ASUS system |

## Repository layout

- `flake.nix` — flake inputs and host definitions.
- `hosts/` — per-host system and hardware configuration.
- `system/` and `nixos-modules/` — shared NixOS modules.
- `home.nix` and `homemanager-modules/` — user applications and desktop configuration.
- `asus/` — ASUS-specific services and configuration.
- `secrets/` — SOPS-encrypted configuration.

## Apply changes

From the repository root, rebuild the intended host:

```sh
sudo nixos-rebuild switch --flake .#thinkpad
# or
sudo nixos-rebuild switch --flake .#asus
```

These configurations contain machine-specific hardware, user, network, and SOPS settings. Review and adapt them before using them on another machine.

## VPN in one terminal

On the ThinkPad, run `vpn-shell` to open a shell with its own WireGuard
connection. It asks for your sudo password and closes the connection when you
exit the shell. You can also run one command, for example `vpn-shell ssh host`.
The tunnel uses the existing WireGuard configuration: its allowed networks go
through the VPN, while other traffic uses the regular connection. Stop the
desktop VPN first, since both connections use the same WireGuard identity.

For the University of Utah, run `vpn-shell --uofu` from a graphical session
or prefix a single command, for example `vpn-shell --uofu ssh user@host`.
After sudo, sign in with your uNID and complete Duo in the login window.
This uses [CHPC's Linux setup](https://www.chpc.utah.edu/documentation/software/vpn.php)
with OpenConnect and GlobalProtect at `vpn.utah.edu`. The VPN routes and DNS
apply only to that shell and its children. Exiting the shell or finishing
the command disconnects the tunnel.

## Secure Boot on the ThinkPad

The ThinkPad is configured to use Lanzaboote and `sbctl`. Secure Boot is not
active until you restore the keys, install and test the signed bootloader, and enroll
those keys in the firmware. Before starting, have a working recovery USB, your
LUKS passphrase, and a backup of your data. Keep the private keys in
`/var/lib/sbctl` out of Git. An encrypted backup is stored at
`secrets/secureboot-thinkpad.json`; back up the SOPS age identity offline.

1. Make sure all files referenced by the flake are tracked by Git (new files can
   be included with `git add -N <file>`). Restore the encrypted keys once, before
   the first rebuild. Do not overwrite an existing key set: if either path exists,
   stop and determine which keys the machine uses before proceeding.

   ```sh
   sudo test ! -e /var/lib/sbctl/keys && sudo test ! -e /var/lib/sbctl/GUID
   sudo install -d -m 700 /var/lib/sbctl
   SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt" \
     nix shell .#nixosConfigurations.thinkpad.pkgs.sops -c bash -o pipefail -c \
       'sops --decrypt --input-type json --output-type binary secrets/secureboot-thinkpad.json | sudo tar --no-same-owner --keep-old-files -xf - -C /var/lib/sbctl'
   ```

   Run the first line separately and proceed only if it succeeds. The encrypted
   archive is a backup; Lanzaboote signs with the restored root-owned keys in
   `/var/lib/sbctl`. If you rotate the keys, update the encrypted backup too.

2. Install the signed boot files while Secure Boot is still disabled:

   ```sh
   sudo nixos-rebuild switch --flake .#thinkpad
   sudo sbctl verify
   ```

   Confirm that the bootloader and the Lanzaboote EFI generation you intend to
   boot are signed. Old systemd-boot files or separate kernel files may appear
   unsigned; investigate any unexpected entries before proceeding. Reboot and
   confirm that the new generation boots and unlocks the disk.

3. Enter the ThinkPad firmware settings. Under Security → Secure Boot, enable
   Secure Boot and select **Reset to Setup Mode**, then save with F10. Do not
   select **Clear All Secure Boot Keys**, which also removes the revocation
   database. Boot back into NixOS and confirm `sudo sbctl status` reports Setup
   Mode enabled.

4. Enroll the keys and reboot:

   ```sh
   sudo sbctl enroll-keys --microsoft
   reboot
   ```

   Microsoft certificates are included for compatibility with firmware option
   ROMs and Microsoft-signed boot media; this also trusts those certificates.
   After reboot, check `bootctl status` and `sudo sbctl status` for Secure Boot
   enabled, and run `sudo sbctl verify` again. If the machine cannot boot, use
   firmware settings to disable Secure Boot and recover from your USB.

See the upstream [preparation](https://github.com/nix-community/lanzaboote/blob/v1.2.0/docs/getting-started/prepare-your-system.md)
and [ThinkPad enrollment](https://github.com/nix-community/lanzaboote/blob/v1.2.0/docs/getting-started/enable-secure-boot.md)
guides for details.
