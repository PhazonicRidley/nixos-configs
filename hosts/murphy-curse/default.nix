# MurphyCurse - Desktop workstation with NVIDIA and KDE Plasma
{
  inputs,
  pkgs,
  options,
  ...
}:

let
  optnixLib = inputs.optnix.mkLib pkgs;
in
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/nvidia.nix
    ../../modules/nixos/desktop-plasma.nix
    ../../modules/nixos/gaming.nix
    ../../modules/nixos/avahi.nix
    inputs.nixos-cli.nixosModules.nixos-cli
    inputs.optnix.nixosModules.optnix
  ];

  # Hostname
  networking.hostName = "MurphyCurse";

  # ZFS: hostId must stay constant or the pool won't auto-import
  networking.hostId = "5ebe9258";
  boot.supportedFilesystems = [ "zfs" ];
  boot.zfs.forceImportRoot = false;
  services.zfs.autoScrub.enable = true;

  # Kernel pinned to a ZFS-compatible series; check
  # pkgs.linuxPackages_X_Y.zfs_2_4.meta.broken before bumping
  boot.kernelPackages = pkgs.linuxPackages_7_3;
  boot.kernelParams = [ "usbcore.autosuspend=-1" ];

  # User configuration
  users.defaultUserShell = pkgs.zsh;
  users.users.phazonic = {
    isNormalUser = true;
    description = "Madeline Schneider";
    shell = pkgs.zsh;
    extraGroups = [
      "networkmanager"
      "wheel"
      "docker"
      "dialout"
    ];
    packages = with pkgs; [
      nushell
    ];
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDlWOd2WgZqVrbSn+1aNJszcFLyLLDAoimjBhfjhI7IkLeztUw5Bq21lUCgX6NbSpwQpXcsu5BGVLdpUn5rctsheBG7sNnf8PUAsKC3eEosBq1Z/If/uFVKe+KIIHDbALYWtONS51DRM2nLQ/FuKcx0MTVB7Fwwtp82otRWfWD7CjDD9Eq1O+wvhWYDdlC66KK+6j2SJNDYh4D4CHm2PlAQjoRyFiPaylmXTPZV8M8LXcnir6s8wI/DH2EuDJu8a0UOYudUHnzfi+xhysSLoS21/ZP3aLc3yHFbSUTBtwRi27c6LyagO/24Q8RV6tB2PyMnklJC3qCkphmHJ39+CBDCIcgx6WjmV6NTVLuWWJ/qsf0NUW4chcRd1LaQoFgiFroaIRfgajCZqF4boshK9x8NsPoaIFg/f0YqyxEWZj7q6MEJ2O2Nyx92WHIeBWhahTQQPGM6/2P8CwAEcbtOKKEUX4E7+1Q4+3SZXT1zjbNA0zDf+ebhsiVSgXq83oFJauE= phazonic@Madelines-Laptop.local"
    ];
  };

  # Serial device support
  networking.modemmanager.enable = true;
  services.brltty.enable = false;
  services.udev.extraRules = ''
    KERNEL=="ttyUSB[0-9]*", MODE="0666"
    KERNEL=="ttyACM[0-9]*", MODE="0666"
  '';

  # NixOS CLI
  programs.nixos-cli = {
    enable = true;
    settings = { };
  };

  # optnix configuration
  programs.optnix = {
    enable = true;
    settings = {
      scopes = {
        murphy-curse = {
          options-list-file = optnixLib.mkOptionsList { inherit options; };
          evaluator = "nix eval ${inputs.self}#nixosConfigurations.MurphyCurse.config.{{ .Option }}";
        };
      };
      default_scope = "murphy-curse";
    };
  };

  # Firefox
  programs.firefox.enable = true;

  # Additional system packages
  environment.systemPackages = with pkgs; [
    curl
    neovim
    git
    ntfs3g
    nixd
    nixfmt
    bottles
  ];

  # Additional nix-ld libraries
  programs.nix-ld.libraries = with pkgs; [
    libxml2
  ];

  # Flatpak
  services.flatpak = {
    enable = true;
    packages = [
      "org.signal.Signal"
      "com.github.tchx84.Flatseal"
    ];

    overrides = {
      "org.signal.Signal".Environment = {
        SIGNAL_PASSWORD_STORE = "gnome-libsecret";
      };
    };
  };

  # RGB
  services.hardware.openrgb = {
    enable = true;
    package = pkgs.openrgb-with-all-plugins;
    motherboard = "amd";
    server.port = 6742;
    # Profile saved in /var/lib/OpenRGB/profiles (OpenRGB GUI -> Save Profile)
    startupProfile = "gpu";
  };

  hardware.xpadneo.enable = true;

  # Firewall
  networking.firewall.allowedTCPPorts = [
    22
    8080
    10809
  ];
  networking.firewall.allowedUDPPorts = [
    67
    69
    4011
  ];

  networking.hosts = {
    "100.106.26.109" = [ "aria" ];
    "10.177.20.3" = [ "jamespi" ];
  };

  # Home-manager user config
  home-manager.users.phazonic = import ./home.nix;
  home-manager.extraSpecialArgs = {
    inherit inputs;
    username = "phazonic";
    isGlobalPkgs = false;
  };

  security.pki.certificateFiles = [
    ../../certs/madeline-ca.crt
  ];

  system.stateVersion = "25.11";
}
