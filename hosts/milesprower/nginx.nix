{
  config,
  lib,
  pkgs,
  domains,
  ...
}:
let
  intDomain = "int.${domains.com}";

  # copyparty (RetroNAS file server) still runs on RoboServer
  copyparty = "192.168.20.2:3923";
  biggerUploadConf = "client_max_body_size 2G;";

  # Shared vhost helpers (see modules/nixos/nginx.nix)
  inherit (config.coreNginx.helpers) withInternalCert withInternalOnly;

  lanCertHosts = {
    "phazonic.lan" = { };

    # Download page for the LAN CA cert
    "ca.phazonic.lan" = {
      root = pkgs.linkFarm "lan-ca" { "madeline-ca.crt" = ../../certs/madeline-ca.crt; };
      locations = {
        "/" = {
          tryFiles = "/madeline-ca.crt =404";
          extraConfig = ''
            add_header Content-Disposition "attachment; filename=madeline-ca.crt";
          '';
        };

        "/madeline-ca.crt".tryFiles = "$uri $uri/ =404";
      };
    };
  };
in
{
  imports = [ ../../modules/nixos/nginx.nix ];

  coreNginx = {
    enable = true;
    domain.core = domains.com;
    lanDomain = "phazonic.lan";
    openFirewall = true;

    proxies =
      # name -> backend address, see ./proxies.nix.
      # `user` is for the SSH jump box, not nginx, so it's dropped here.
      # Each becomes https://<name>.int.<domain>, restricted to coreNginx.internalSources.
      lib.mapAttrs (
        _: p:
        removeAttrs p [ "user" ]
        // {
          internal = true;
          websockets = true; # HA frontend and the printer UIs need websocket upgrades
        }
      ) (import ./proxies.nix)
      // {
        # Shlink web UI; the API under /rest/ is added below (same origin as the UI)
        shlink = {
          backend = "127.0.0.1:8081";
          internal = true;
        };

        # Served as both retronas.int.<domain> (publicly trusted cert) and retronas.phazonic.lan
        retronas = {
          backend = copyparty;
          internal = true;
          extraConfig = biggerUploadConf;
        };
        retronas_lan = {
          backend = copyparty;
          internal = true;
          subdomainOverride = "retronas";
          tls = "lanCert";
          extraConfig = biggerUploadConf;
        };

        slicer = {
          backend = "127.0.0.1:6868";
          internal = true;
          extraConfig = biggerUploadConf;
        };
      };
  };

  # Wildcard cert for *.int.<domain> (DNS-01 via DreamHost)
  coreAcme.certs.${intDomain}.primaryDomain.wildcard = true;

  services.nginx.virtualHosts = {
    # Short links: browsers opening the bare host go to the web UI, the rest is Shlink
    "sh" = withInternalCert (withInternalOnly {
      locations."= /" = {
        proxyPass = "http://127.0.0.1:8080";
        recommendedProxySettings = true;
        extraConfig = ''
          if ($http_accept ~* "text/html") {
            return 301 https://shlink.${intDomain};
          }
        '';
      };

      locations."/" = {
        proxyPass = "http://127.0.0.1:8080";
        recommendedProxySettings = true;
      };
    });

    ${intDomain} = withInternalOnly {
      useACMEHost = intDomain;
      forceSSL = true;
    };

    # Merged into the shlink proxy above
    "shlink.${intDomain}".locations."/rest/".proxyPass = "http://127.0.0.1:8080"; # Shlink API
  }
  // lib.mapAttrs (
    name: cfg:
    withInternalCert (withInternalOnly (cfg // { serverAliases = [ "${name}.phazonic.internal" ]; }))
  ) lanCertHosts;
}
