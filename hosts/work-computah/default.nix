# WorkComputah - Work computer configuration I have for macbook pro
{
  inputs,
  pkgs,
  ...
}:
let
  primaryUser = "madeline.schneider";
in
{
  imports = [
    ../../modules/darwin/base.nix
    inputs.home-manager.darwinModules.home-manager
  ];

  darwinBase = {
    enable = true;
    inherit primaryUser;
    hostPlatform = "aarch64-darwin";

    additionalBrews = [
      "colima"
      "docker"
      "docker-compose"
      "qemu"
      "lima-additional-guestagents"
    ];

    additionalCasks = [
      "obsidian"
      "utm"
    ];

  };

  # Hostname
  networking.hostName = "WorkComputah";

  # User. programs.zsh.enable puts this zsh on PATH and in /etc/shells.
  programs.zsh.enable = true;
  users.users."madeline.schneider" = {
    home = "/Users/madeline.schneider";
    shell = pkgs.zsh;
  };

  # Home-manager
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    users."${primaryUser}" = import ./home.nix;
    extraSpecialArgs = {
      inherit inputs;
      username = primaryUser;
    };
    sharedModules = [
      inputs.mac-app-util.homeManagerModules.default
    ];
  };
}
