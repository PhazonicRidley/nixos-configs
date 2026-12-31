{
  description = "Unified NixOS/Darwin configurations";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";

    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko.url = "github:nix-community/disko";

    nixos-raspberrypi = {
      # Pinned to a release, so `nix flake update` doesn't change the Pi's kernel.
      # To update: pick a newer tag from https://github.com/nvmd/nixos-raspberrypi/tags
      url = "github:nvmd/nixos-raspberrypi/v1.20261209.0";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # NixOS tools
    nixos-cli.url = "github:nix-community/nixos-cli";
    optnix.url = "sourcehut:~watersucks/optnix";

    # Desktop (MurphyCurse)
    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # Darwin
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
    mac-app-util = {
      url = "github:hraban/mac-app-util";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    vscode-server = {
      url = "github:nix-community/nixos-vscode-server";
    };

    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      nix-darwin,
      vscode-server,
      sops-nix,
      nixos-raspberrypi,
      ...
    }@inputs:
    let
      domains = {
        com = "phazonicridley.com";
        xyz = "phazonicridley.xyz";
      };

      forAllSystems =
        f:
        nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ] (
          system: f nixpkgs.legacyPackages.${system}
        );

      # Helper for standalone home-manager.
      # With --impure, the user/home are taken from $USER/$HOME so these dotfiles
      # work for any account (including root). Pure evaluation sees empty env
      # vars and falls back to "phazonic".
      mkHome =
        {
          system,
          username ? null,
        }:
        let
          inherit (nixpkgs) lib;
          envUser = builtins.getEnv "USER";
          envHome = builtins.getEnv "HOME";
          useEnv = username == null && envUser != "";
          user =
            if username != null then
              username
            else if useEnv then
              envUser
            else
              "phazonic";
        in
        home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages.${system};
          extraSpecialArgs = {
            inherit inputs;
            username = user;
          };
          modules = [
            ./home
          ]
          ++ lib.optional (useEnv && envHome != "") {
            home.homeDirectory = lib.mkForce envHome;
          };
        };
    in
    {
      nixosConfigurations = {
        MurphyCurse = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs; };
          modules = [
            ./hosts/murphy-curse
            inputs.nix-flatpak.nixosModules.nix-flatpak
          ];
        };

        RoboServer = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = {
            inherit inputs;
            wanIface = "enp39s0";
            gamingVlanInfo = {
              iface = "gayming";
              net = "192.168.69.0/24";
            };
            inherit domains;
          };
          modules = [
            ./hosts/robo-server
            vscode-server.nixosModules.default
            sops-nix.nixosModules.sops
          ];
        };

        MilesPrower = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs domains; };
          modules = [
            ./hosts/milesprower
            sops-nix.nixosModules.sops
          ];
        };

        Aria = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = {
            inherit inputs domains;
          };
          modules = [
            ./hosts/aria
            sops-nix.nixosModules.sops
          ];
        };

        # The system and home-manager use our unstable nixpkgs. The kernel and
        # firmware still come from nixos-raspberrypi's own pinned nixpkgs
        # (not followed on purpose) so they hit its binary cache instead of
        # rebuilding the kernel on every nixpkgs bump. See hosts/jamespi.
        JamesPi = nixos-raspberrypi.lib.nixosSystem {
          inherit nixpkgs;
          specialArgs = {
            inherit inputs domains;
          };
          modules = [
            {
              # RPi 3 only exposes `base`. Bluetooth reuses the board-agnostic
              # module (same file the rpi4/rpi5/rpi02 entries point at).
              # No usb-gadget-ethernet: the 3B+ micro-USB port is power-only.
              imports = with nixos-raspberrypi.nixosModules; [
                raspberry-pi-3.base
                raspberry-pi-4.bluetooth
              ];
            }
            ./hosts/jamespi
          ];
        };

      };

      darwinConfigurations = {
        Xiao = nix-darwin.lib.darwinSystem {
          specialArgs = {
            inherit inputs;
            user = "phazonic";
          };
          modules = [ ./hosts/xiao ];
        };

        WorkComputah = nix-darwin.lib.darwinSystem {
          specialArgs = {
            inherit inputs;
            user = "madeline.schneider";
          };
          modules = [ ./hosts/work-computah ];
        };
      };

      # Standalone home-manager for arbitrary machines
      homeConfigurations = {
        "phazonic@linux" = mkHome { system = "x86_64-linux"; };
        "phazonic@darwin" = mkHome { system = "aarch64-darwin"; };
        "phazonic@linux-arm" = mkHome { system = "aarch64-linux"; };
      };

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          name = "nixos-configs";
          packages = with pkgs; [
            ansible
            ansible-lint
            yamllint
            nixos-rebuild
            sops
          ];
          ANSIBLE_CALLBACK_RESULT_FORMAT = "yaml";
        };
      });

    };
}
