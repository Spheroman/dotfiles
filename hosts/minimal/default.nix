# hosts/minimal/default.nix
# Minimal TTY-only configuration for emergency recovery
{ config, lib, pkgs, ... }:

{
  imports = [
    ../../modules/core
  ];

  networking.hostName = "nixos-minimal";

  # No graphical environment - pure TTY recovery mode
  # This is intentionally minimal for debugging

  # Enable SSH for remote recovery
  services.openssh = {
    enable = true;
    # Recovery image: root may log in, and since root has no authorized key
    # here, a password alone has to work. modules/core's key exchange (PQ
    # only) still applies; its "key AND password" rule becomes "password,
    # with or without a key". Never a key alone.
    settings.PermitRootLogin = lib.mkForce "yes";
    settings.AuthenticationMethods = lib.mkForce "publickey,password password";
  };

  # Basic recovery packages
  environment.systemPackages = with pkgs; [
    vim
    git
    htop
    tmux
    curl
    wget
    parted
    gptfdisk
    e2fsprogs
    btrfs-progs
  ];

  # Serial console for debugging
  boot.kernelParams = [ "console=tty0" "console=ttyS0,115200" ];

  # Simple boot loader menu
  boot.loader.timeout = 5;

  system.stateVersion = "25.11";
}
