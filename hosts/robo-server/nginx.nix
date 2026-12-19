{
  domains,
  config,
  ...
}:

let
  conan_domain = "conan.${domains.xyz}";
  jfrog_domain = "jfrog.${domains.xyz}";

  # Shared vhost helpers (see modules/nixos/nginx.nix). RoboServer's 443 is reachable from
  # the internet, so internal vhosts go through withInternalOnly (coreNginx.internalSources).
  inherit (config.coreNginx.helpers) withInternalCert withInternalOnly;

  # copyparty (RetroNAS file server), served as both retronas.phazonic.lan and retronas.int.<domain>
  copypartyLocation = {
    proxyPass = "http://127.0.0.1:3923";
  };

  internalHosts = {
    "phazonic.lan" = { };

    "ca.phazonic.lan" = {

      root = "/var/www";
      locations = {
        "/" = {
          tryFiles = "/madeline-ca.crt =404";
          extraConfig = ''
            add_header Content-Disposition "attachment; filename=madeline-ca.crt";
          '';
        };

        "/madeline-ca.crt" = {
          tryFiles = "$uri $uri/ =404";
        };
      };
    };

    "retronas.phazonic.lan" = {
      locations."/" = copypartyLocation;
    };
  };

in
{
  imports = [ ../../modules/nixos/nginx.nix ];

  coreNginx = {
    enable = true;
    domain.core = domains.com;
    lanDomain = "phazonic.lan";
    # 80/443 are opened per interface in ./default.nix, not globally
    openFirewall = false;

    proxies = {
      # Shlink web UI; the API under /rest/ is added below (same origin as the UI)
      shlink = {
        backend = "127.0.0.1:8081";
        websockets = false;
      };

      # Same copyparty backend as retronas.phazonic.lan, but with the publicly trusted *.int cert
      retronas = {
        backend = "127.0.0.1:3923";
        websockets = false;
      };

      # Public, behind Cloudflare
      ce = {
        backend = "localhost:10242";
        internal = false;
        tls = "cloudflare";
        domainOverride = domains.xyz;
        websockets = false;
      };
      libhal = {
        backend = "localhost:3000";
        internal = false;
        tls = "cloudflare";
        domainOverride = domains.xyz;
        websockets = false;
      };
      # Extra locations are added below
      conan = {
        backend = "localhost:9300";
        internal = false;
        tls = "cloudflare";
        domainOverride = domains.xyz;
        websockets = false;
      };
    };
  };

  coreAcme.certs."int.${domains.com}".primaryDomain.wildcard = true;

  services.nginx = {
    clientMaxBodySize = "2G";

    virtualHosts = {

      "sh" = withInternalCert (withInternalOnly {
        locations."= /" = {
          proxyPass = "http://127.0.0.1:8080";
          recommendedProxySettings = true;
          extraConfig = ''
            if ($http_accept ~* "text/html") {
              return 301 https://shlink.int.${domains.com};
            }
          '';
        };

        locations."/" = {
          proxyPass = "http://127.0.0.1:8080";
          recommendedProxySettings = true;
        };
      });

      # Merged into the shlink proxy above
      "shlink.int.${domains.com}".locations."/rest/".proxyPass = "http://127.0.0.1:8080"; # Shlink API

      "a.int.${domains.com}" = withInternalOnly {
        useACMEHost = "int.${domains.com}";
        forceSSL = true;
      };
      "int.${domains.com}" = withInternalOnly {
        useACMEHost = "int.${domains.com}";
        forceSSL = true;
      };

      "${jfrog_domain}".globalRedirect = conan_domain;

      # Merged into the conan proxy above
      "${conan_domain}" = {
        locations."/ui/" = {
          alias = "/var/conan/data/";
          extraConfig = ''
            				disable_symlinks if_not_owner;	
            				autoindex on;
            				'';

        };

        locations."/" = {
          #proxyWebsockets = true;
          #extraConfig = ''
          #proxy_set_header Host $host;
          #proxy_set_header X-Real-IP $remote_addr;
          #proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          #proxy_set_header X-Forwarded-Proto $scheme;
          #proxy_set_header User-Agent $http_user_agent;
          #'';
          extraConfig = ''
            				client_max_body_size 2G;
            				proxy_request_buffering off;
                        			if ($http_user_agent ~* "(Mozilla|Chrome|Safari|Firefox|Edge)") {
                            			return 301 /ui$request_uri;
                        			}
                      			'';
        };

      };

      "retronas" = withInternalCert (withInternalOnly {
        locations."/" = {
          extraConfig = ''
            return 301 $scheme://retronas.phazonic.lan$request_uri;
          '';
        };
      });

      # "${domains.com}" = {
      #   useACMEHost = domains.com;
      #   forceSSL = true;
      #   locations."/" = { };
      # };
    }
    // (builtins.mapAttrs (
      name: cfg:
      withInternalCert (
        withInternalOnly (
          cfg
          // {
            serverAliases = [ "${name}.phazonic.internal" ];
          }
        )
      )
    ) internalHosts);
  };
}
