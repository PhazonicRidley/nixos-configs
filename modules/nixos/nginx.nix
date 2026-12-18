{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.coreNginx;
in
{
  imports = [ ../../utils/types.nix ];
  options.coreNginx = {
    enable = lib.options.mkEnableOption "Base Nginx for all servers";

    package = lib.options.mkPackageOption pkgs "nginx" {
      default = pkgs.nginx;
      defaultText = "pkgs.nginx";
    };

  };
}
