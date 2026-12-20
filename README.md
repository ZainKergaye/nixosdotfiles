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
