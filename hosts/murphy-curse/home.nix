# MurphyCurse home-manager configuration
# Desktop workstation with KDE Plasma
{ inputs, pkgs, ... }:

let
  optnixLib = inputs.optnix.mkLib pkgs;
in
{
  nixpkgs.config.allowUnfree = true;

  imports = [
    ../../home
    ../../modules/home-manager/nushell.nix
    ../../modules/home-manager/kitty.nix
    ../../modules/home-manager/plasma.nix
    ../../modules/home-manager/vscode.nix
    ../../modules/home-manager/obsidian.nix
    inputs.optnix.homeModules.optnix
    inputs.plasma-manager.homeModules.plasma-manager
  ];

  # Optnix configuration
  programs.optnix = {
    enable = true;
    settings.scopes = {
      hm = {
        description = "home-manager options for all systems";
        options-list-file = optnixLib.hm.mkOptionsListFromHMSource {
          home-manager = inputs.home-manager;
        };
      };
    };
  };

  # Desktop applications
  programs.discord.enable = true;
  programs.lutris.enable = true;

  # Machine-specific VSCode nixd options
  programs.vscode.profiles.default.userSettings."nix.serverSettings" = {
    nixd = {
      formatting.command = [ "nixfmt" ];
      options = {
        nixos.expr = ''(builtins.getFlake (builtins.getEnv "NIXOS_CONFIG")).nixosConfigurations.MurphyCurse.options'';
        home-manager.expr = ''(builtins.getFlake (builtins.getEnv "NIXOS_CONFIG")).homeConfigurations."phazonic@linux".options'';
        nixpkgs.expr = "${inputs.nixpkgs}";
      };
    };
  };

  # Desktop packages
  home.packages = with pkgs; [
    kdePackages.kate
    telegram-desktop
    chromium
    google-chrome
    element-desktop
    iputils
    dnsutils
    papirus-icon-theme
    usbutils
    fio
    udisks
    prismlauncher
    orca-slicer
  ];

  # Dynamic NIXOS_CONFIG pointing to the flake
  home.sessionVariables.NIXOS_CONFIG = toString inputs.self;
}
