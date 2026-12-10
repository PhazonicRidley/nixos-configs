# Recovery tooling for all NixOS machines
# Makes emergency/rescue mode (root shell) usable: networking, disk, nix and
# NixOS tools are guaranteed to be on root's PATH.
{ lib, pkgs, ... }:

{
  imports = [
    # Ensures `nix` has flakes + nix-command enabled
    ../common/nix-settings.nix
  ];

  # Keep nixos-rebuild, nixos-enter, nixos-install, nixos-generate-config,
  # nixos-version, nixos-option available even if something tries to strip them.
  system.disableInstallerTools = lib.mkForce false;

  users.users.root.packages = with pkgs; [
    # Core userland
    coreutils
    util-linux
    findutils
    gnugrep
    gnused
    gawk
    diffutils
    less
    which
    file
    procps
    psmisc
    lsof
    strace

    # Archives
    gnutar
    gzip
    xz
    zstd
    rsync

    # Networking
    iproute2
    iputils
    nettools
    dnsutils
    ethtool
    curl
    wget
    openssh

    # Disks and filesystems
    e2fsprogs
    dosfstools
    ntfs3g
    parted
    gptfdisk
    cryptsetup
    lvm2
    smartmontools

    # Hardware info
    pciutils
    usbutils

    # Editing / config repo access (flakes need git)
    vim
    nano
    git
    tmux
    htop
  ];
}
