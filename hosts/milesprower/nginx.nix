{
  lib,
  domains,
  ...
}:
let
  intDomain = "int.${domains.com}";
in
{
  imports = [ ../../modules/nixos/nginx.nix ];

  coreNginx = {
    enable = true;
    domain.core = domains.com;
    openFirewall = true;

    # name -> backend address, shared with RoboServer's DNS config.
    # `user` is for the SSH jump box, not nginx, so it's dropped here.
    # Each becomes https://<name>.int.<domain>, restricted to coreNginx.internalSources.
    proxies = lib.mapAttrs (
      _: p:
      removeAttrs p [ "user" ]
      // {
        internal = true;
        websockets = true; # HA frontend and the printer UIs need websocket upgrades
      }
    ) (import ./proxies.nix);
  };

  # Same wildcard cert RoboServer uses for *.int.<domain> (DNS-01 via DreamHost)
  coreAcme.certs.${intDomain}.primaryDomain.wildcard = true;
}
