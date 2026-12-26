# Shared NixOS base configuration
# Common settings for all NixOS machines
{ inputs, pkgs, ... }:

{
  imports = [
    ../common/nix-settings.nix
    ./recovery.nix
    inputs.home-manager.nixosModules.home-manager
  ];

  # Bootloader
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 5;

  # Timezone and locale
  time.timeZone = "America/Los_Angeles";

  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Networking base
  networking.networkmanager.enable = true;

  # Docker
  virtualisation.docker.enable = true;

  # Shell
  programs.zsh.enable = true;

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Let phazonic copy unsigned (locally built) store paths in, e.g. for
  # `nixos-rebuild --target-host phazonic@host --sudo` from another machine.
  # Merged with the NixOS default, so root stays trusted.
  nix.settings.trusted-users = [ "phazonic" ];

  # SSH
  services.openssh.enable = true;

  # Printing
  services.printing.enable = true;

  # nix-ld for running non-NixOS binaries
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      zlib
      zstd
    ];
  };

  # Common system packages
  environment.systemPackages = with pkgs; [
    vim
    wget
    tcpdump
    home-manager
    dnsutils
    compose2nix
  ];

  # Home-manager integration
  home-manager = {
    extraSpecialArgs = {
      inherit inputs;
      username = "phazonic";
    };
    backupFileExtension = "backup";
  };
}
