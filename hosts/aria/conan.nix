# Conan package server (moved from RoboServer). Data and server.conf live in /var/conan.
{ domains, config, ... }:
let
  conan_domain = "conan.${domains.xyz}";
  jfrog_domain = "jfrog.${domains.xyz}"; # old name

  inherit (config.coreNginx.helpers) withCloudflareConfigs;
in
{
  virtualisation.oci-containers = {
    backend = "docker";
    containers.conan_server = {
      image = "conanio/conan_server:latest";
      ports = [ "127.0.0.1:9300:9300" ]; # Docker bypasses the firewall, so only nginx may reach it
      volumes = [ "/var/conan:/root/.conan_server" ];
    };
  };

  # Extra locations are added below
  coreNginx.proxies.conan = {
    backend = "127.0.0.1:9300";
    tls = "cloudflare";
    domainOverride = domains.xyz;
  };

  services.nginx.virtualHosts = {
    "${jfrog_domain}" = withCloudflareConfigs { globalRedirect = conan_domain; };

    # Merged into the conan proxy above
    "${conan_domain}".locations = {
      "/ui/" = {
        alias = "/var/conan/data/";
        extraConfig = ''
          disable_symlinks if_not_owner;
          autoindex on;
        '';
      };

      # Browsers get the file listing, conan clients get the server
      "/".extraConfig = ''
        client_max_body_size 2G;
        proxy_request_buffering off;
        if ($http_user_agent ~* "(Mozilla|Chrome|Safari|Firefox|Edge)") {
          return 301 /ui$request_uri;
        }
      '';
    };
  };
}
