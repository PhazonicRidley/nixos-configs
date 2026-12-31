# Xiao - MacBook Pro home-manager configuration
{
  pkgs,
  ...
}:

{
  imports = [
    ../../home
    ../../modules/home-manager/nushell.nix
    ../../modules/home-manager/kitty.nix
    ../../modules/home-manager/vscode.nix
    ../../modules/home-manager/obsidian.nix
  ];

  # Shell aliases for Homebrew LLVM
  home.shellAliases = {
    clang-21 = "/opt/homebrew/opt/llvm@21/bin/clang";
    "clang++-21" = "/opt/homebrew/opt/llvm@21/bin/clang++";
    brew-clangd = "/opt/homebrew/opt/llvm@21/bin/clangd";
  };

  # Extra packages for the shared python3 environment (see ../../home)
  python3Packages = ps: with ps; [
    pyserial
    cmake
    pip
  ];

  # Xiao-specific packages
  home.packages = with pkgs; [
    python313Packages.pyocd

    # TODO: go back to plain stm32loader once nixpkgs fixes it
    # https://github.com/NixOS/nixpkgs/issues/607761
    (stm32loader.overridePythonAttrs (old: {
      # Asks for flit_core <4, but nixpkgs has 4
      pythonRelaxBuildSystem = [ "flit-core" ];
      # Typo in its test settings, which newer pytest rejects
      postPatch = (old.postPatch or "") + ''
        substituteInPlace pyproject.toml --replace-fail hardware_missing missing_hardware
      '';
    }))

    # Build tools
    gcc
  ];

  # Xiao-specific VSCode settings
  programs.vscode.profiles.default.userSettings = {
    "clangd.path" = "/opt/homebrew/opt/llvm@21/bin/clangd";
  };

  # Enable fontconfig for user fonts
  fonts.fontconfig.enable = true;
}
