# Shared home-manager base configuration
# Common settings for all machines (Linux and Darwin)
# Can be used standalone: nix run home-manager -- switch --flake .#phazonic@linux
# Add --impure to install for the current $USER/$HOME instead of phazonic.
{
  pkgs,
  lib,
  config,
  osConfig ? { },
  username ? "phazonic",
  ...
}:

{
  # Extra packages for the shared python3 environment. Hosts append to this
  # instead of adding their own separate python3(.withPackages), which would
  # collide with this one (both would install e.g. bin/pydoc3.13).
  options.python3Packages = lib.mkOption {
    type = lib.types.functionTo (lib.types.listOf lib.types.package);
    default = _ps: [ ];
    description = "Extra python3 packages, as a `ps: [...]` function like python3.withPackages takes.";
  };

  # home-manager rejects `nixpkgs.*` when the host sets useGlobalPkgs (the
  # Darwin hosts); those hosts enable allowUnfree at the system level.
  config.nixpkgs.config = lib.mkIf (!(osConfig.home-manager.useGlobalPkgs or false)) {
    allowUnfree = true;
  };

  config.home = {
    inherit username;
    homeDirectory =
      if pkgs.stdenv.hostPlatform.isDarwin then "/Users/${username}" else "/home/${username}";
    stateVersion = "25.05";

    sessionVariables = {
      EDITOR = "vim";
    }
    // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
      # sops looks in ~/Library/Application Support on macOS
      SOPS_AGE_KEY_FILE = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
    };

    shellAliases = {
      ll = "ls -l";
    };

    packages = with pkgs; [
      claude-code
      (python3.withPackages config.python3Packages)
    ];

  };

  config.programs = {
    home-manager.enable = true;

    # Shell configuration. The plugins list looks for name.plugin.zsh at the
    # package root and silently skips the nixpkgs layouts, so tab completion,
    # history suggestions, and highlighting never started.
    zsh = {
      enable = true;
      enableCompletion = true;
      autosuggestion.enable = true;
      fastSyntaxHighlighting.enable = true;
    };

    bash.enable = true;

    starship = {
      enable = true;
      enableZshIntegration = true;
      enableBashIntegration = true;
      settings = {
        shell = {
          disabled = false;
          format = "[$indicator]($style) ";
          bash_indicator = "🐚";
          zsh_indicator = "⚡";
        };
        nix_shell = {
          disabled = false;
          heuristic = true;
        };
      };
    };

    direnv = {
      enable = true;
      enableNushellIntegration = true;
      enableBashIntegration = true;
      enableZshIntegration = true;
    };

    # Basic Neovim configuration
    neovim = {
      enable = true;
      viAlias = true;
      vimAlias = true;
      initLua = ''
        vim.opt.clipboard = "unnamedplus"
        vim.opt.number = true
        vim.opt.tabstop = 2
        vim.opt.shiftwidth = 2
        vim.opt.expandtab = true
      '';
      withRuby = false;
      withPython3 = false;
    };

    # Git
    git = {
      enable = true;
      settings = {
        user = {
          name = "PhazonicRidley";
          email = "ma13hew@gmail.com";
        };
        init.defaultBranch = "main";
        core.editor = "vim";
        pull.rebase = false;
      };
      ignores = [
        ".DS_Store"
        "*.log"
        "node_modules/"
        "*.env"
        "*.tmp"
        "__pycache__"
      ];
    };

    # Fastfetch
    fastfetch = {
      enable = true;
      settings = {
        modules = [
          "title"
          "separator"
          "os"
          "host"
          "kernel"
          "uptime"
          "packages"
          "shell"
          "de"
          "wm"
          "wmtheme"
          "theme"
          "icons"
          "font"
          "cursor"
          "terminal"
          "cpu"
          {
            type = "gpu";
            format = "{1} {2} @ {3}";
          }
          "memory"
          "swap"
          "disk"
          "localip"
          "locale"
        ];
      };
    };

    # Hyfetch
    hyfetch = {
      enable = true;
      settings = {
        preset = "transgender";
        mode = "rgb";
        light_dark = "dark";
        lightness = 0.65;
        color_align.mode = "horizontal";
        backend = "fastfetch";
        pride_month_disable = false;
      };
    };

    # Tmux
    tmux = {
      enable = true;
      mouse = true;
      extraConfig = ''
        # Modern clipboard integration via OSC 52
        set -g set-clipboard on
        # Vi-style keys for copy mode
        setw -g mode-keys vi
      '';
    };

    # Common utilities
    htop.enable = true;
    bat.enable = true;
  };
}
