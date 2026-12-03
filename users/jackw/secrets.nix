# users/jackw/secrets.nix
# sops-nix (home-manager module), shared by NixOS and the Macs.
#
# Encrypted values live in secrets/secrets.yaml; recipients are in .sops.yaml.
# Decryption key: ~/.config/sops/age/keys.txt, a post-quantum age key. The
# repo carries it only passphrase-encrypted, in secrets/age-identity.age
# (scrypt; symmetric, so safe to publish with a strong passphrase). Every
# machine uses the same key; a new one restores it per README.md. If the key
# changes, reseal it:
#   grep '^AGE-SECRET-KEY-PQ-' ~/.config/sops/age/keys.txt | age -p -o secrets/age-identity.age
#
# Edit secrets:   sops secrets/secrets.yaml   (from the repo root)
# Add a token:    add it under `env:` in the yaml, then add its name to
#                 envSecrets below. It's exported in every new zsh.
{ config, lib, pkgs, inputs, ... }:

let
  # Names under `env:` in secrets.yaml, exported as shell variables.
  envSecrets = [
    "EXAMPLE_TOKEN"
  ];
in
{
  imports = [ inputs.sops-nix.homeManagerModules.sops ];

  sops = {
    defaultSopsFile = ../../secrets/secrets.yaml;
    age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";

    secrets =
      lib.genAttrs (map (n: "env/${n}") envSecrets) (_: { })
      // lib.genAttrs [ "ssh/id_ed25519" "ssh/id_ed25519_work" "ssh/id_ed25519_explorer" ] (name: {
        # id_ed25519 keeps its own passphrase inside the encrypted blob.
        path = "${config.home.homeDirectory}/.${name}";
        mode = "0600";
      });
  };

  # Public halves aren't secret; tracked as plain files.
  home.file.".ssh/id_ed25519.pub".source = ../../secrets/id_ed25519.pub;
  home.file.".ssh/id_ed25519_work.pub".source = ../../secrets/id_ed25519_work.pub;
  home.file.".ssh/id_ed25519_explorer.pub".source = ../../secrets/id_ed25519_explorer.pub;

  programs.zsh.initContent = lib.mkAfter (lib.concatMapStrings (n: ''
    [[ -r ${config.sops.secrets."env/${n}".path} ]] && export ${n}="$(<${config.sops.secrets."env/${n}".path})"
  '') envSecrets);

  # CLIs for editing secrets/secrets.yaml and handling the age key.
  home.packages = with pkgs; [
    age
    sops
  ];
}
