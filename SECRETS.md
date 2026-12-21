# Encrypted credentials

`secrets/credentials.yaml` is encrypted with SOPS and age. It contains the
ThinkPad WireGuard config, SSH identities, and the GPG secret key, ownertrust,
and revocation certificate. NixOS decrypts the WireGuard config at activation;
Home Manager installs the SSH keys and imports the GPG key when the user
systemd session starts.

## Recovery key

The age identity is stored outside this repository at
`~/.config/sops/age/keys.txt`. Back it up to an encrypted external drive or a
password manager before reinstalling. The encrypted repository cannot be
decrypted without this identity. Never commit or share the identity file.

Restore it before applying the NixOS configuration:

```sh
install -Dm600 /path/to/secure-backup/keys.txt \
  ~/.config/sops/age/keys.txt
```

The public age recipient used to encrypt the file is recorded in `.sops.yaml`;
it is safe to keep in this repository.

## ThinkPad Secure Boot keys

`secrets/secureboot-thinkpad.json` is a SOPS-encrypted archive containing the
ThinkPad's `sbctl` keys and owner GUID. It uses the same age identity as the
other secrets. Follow the Secure Boot section of the README to restore it into
`/var/lib/sbctl` before installing Lanzaboote. The restored keys are kept on the
machine for bootloader signing; SOPS does not automatically replace them. If
keys are rotated, create a new encrypted backup before enrolling them. Never
commit the decrypted archive or private keys.
