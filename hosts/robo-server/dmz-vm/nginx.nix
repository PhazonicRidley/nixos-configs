{ domains, ... }:

let
  conan_domain = "conan.${domains.xyz}";
  jfrog_domain = "jfrog.${domains.xyz}";
in
{
  imports = [ ../../../modules/nixos/nginx.nix ];

  # Public sites only. Internal ones (*.int, *.phazonic.lan, sh) are on MilesPrower.
  coreNginx = {
    enable = true;
    domain.core = domains.com;
    # 80/443 are opened per interface in ./default.nix, not globally
    openFirewall = false;

    proxies = {
      # Public, behind Cloudflare
      ce = {
        backend = "localhost:10242";
        tls = "cloudflare";
        domainOverride = domains.xyz;
      };
      # Extra locations are added below
      conan = {
        backend = "localhost:9300";
        tls = "cloudflare";
        domainOverride = domains.xyz;
      };
    };
  };

  services.nginx = {
    clientMaxBodySize = "2G";

    virtualHosts = {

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
          extraConfig = ''
            				client_max_body_size 2G;
            				proxy_request_buffering off;
                        			if ($http_user_agent ~* "(Mozilla|Chrome|Safari|Firefox|Edge)") {
                            			return 301 /ui$request_uri;
                        			}
                      			'';
        };

      };

    };
  };
}
