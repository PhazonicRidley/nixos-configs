{
  domains,
  config,
  ...
}:
let
  matrix_domain = "matrix.${domains.com}";
  libhal_domain = "libhal.${domains.xyz}";
  jfrog_domain = "jfrog.${libhal_domain}";
  teamTrackerDomain = "teamtracker.${domains.xyz}";

  # TODO: Refactor this out as its duplicate code from roboserver's nginx config
  withCloudflareConfigs =
    attr:
    {
      forceSSL = true;
      sslCertificate = ../../certs/cloudflare-cert.pem;
      sslCertificateKey = config.sops.secrets."cloudflare/key".path;
    }
    // attr;

  intCert = {
    sslCertificate = ../../certs/wildcard-internal-lan.crt;
    sslCertificateKey = config.sops.secrets."lan-cert/key".path;
  };

  withInternalCert =
    attr:
    {
      enableACME = false;
      forceSSL = false;
      addSSL = true;
      inherit (intCert) sslCertificate sslCertificateKey;

    }
    // attr;

  inherit (config.coreNginx.helpers) withCloudflareConfigs;
in
{
  imports = [ ../../modules/nixos/nginx.nix ];

  coreNginx = {
    enable = true;
    domain.core = domains.com;

    proxies = {
      # git-libhal.<xyz>
      git-libhal = {
        backend = "127.0.0.1:3000";
        tls = "cloudflare";
        domainOverride = domains.xyz;
        extraConfig = "client_max_body_size 512M;";
      };

      # teamtracker.<xyz>
      teamtracker = {
        backend = "localhost:8080";
        tls = "cloudflare";
        domainOverride = domains.xyz;
        extraConfig = "client_max_body_size 512M;";
      };

      # matrix.<com>, with the <com> wildcard cert
      matrix = {
        backend = "127.0.0.1:8008";
      };
    };
  };

  coreAcme.certs.${domains.com}.primaryDomain.wildcard = true;

  services.nginx = {
    clientMaxBodySize = "2G";

    virtualHosts = {
      "${libhal_domain}" = withCloudflareConfigs {
        locations."/" = {
          # TODO: this is to be the docs
        };
      };

<<<<<<< HEAD
=======
      "${forgejo_domain}" = withCloudflareConfigs {
        forceSSL = true;
        extraConfig = "client_max_body_size 512M;";
        locations."/".proxyPass = "http://127.0.0.1:3000";
      };

    
      "${teamTrackerDomain}" = withCloudflareConfigs {
        forceSSL = true;
        extraConfig = "client_max_body_size 512M;";

        locations."/" = {
          proxyPass = "http://localhost:8080";
        };
      };

>>>>>>> 00616ad (aria: added teamtracker api backend)
      "${domains.com}" = {
        useACMEHost = domains.com;
        forceSSL = true;
        locations."= /.well-known/matrix/server".extraConfig =
          let
            body = {
              "m.server" = "${matrix_domain}:443";
            };
          in
          ''
            add_header Content-Type application/json;
            return 200 '${builtins.toJSON body}';
          '';

        locations."= /.well-known/matrix/client".extraConfig =
          let
            body = {
              "m.homeserver" = {
                "base_url" = "https://${matrix_domain}";
              };
              "m.identity_server" = {
                "base_url" = "https://vector.im";
              };
            };
          in
          ''
              				add_header Content-Type application/json;
              				add_header Access-Control-Allow-Origin *;
              				return 200 '${builtins.toJSON body}';
            			   '';

        locations."/" = {
          return = "404";
        };
      };

    };
  };
}
