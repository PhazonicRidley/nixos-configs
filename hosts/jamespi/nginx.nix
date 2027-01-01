{
  config,
  lib,
  pkgs,
  ...
}:
let
  archivalDomain = {
    core = "jamesschneider.com";
    internalSubDomain = "archive";
  };
  archiveHost = "${archivalDomain.internalSubDomain}.${archivalDomain.core}";

  inherit (config.coreNginx.helpers) withInternalOnly;

  # subdomain -> original site name, shown on the index page
  sites = {
    james = "jamesschneider.com";
    schippix = "schippix.com";
    fullfrontalmusic = "fullfrontalmusic.com";
    famousstrangers = "famousstrangers.com";
    matthew = "matthewschneider.net";
    schipperkepictures = "schipperkepictures.com";
    stem3 = "stem3.matthewschneider.net";
    ding = "ding.jamesschneider.com";
  };

  mkLink = url: label: ''<li><a href="${url}">${label}</a></li>'';

  indexPage = pkgs.writeTextDir "index.html" ''
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Site archive</title>
      <style>
        :root { color-scheme: light dark; }
        body { font: 1.1rem/1.6 system-ui, sans-serif; max-width: 36rem; margin: 3rem auto; padding: 0 1rem; }
        li { margin: 0.5rem 0; }
      </style>
    </head>
    <body>
      <h1>Site archive</h1>
      <ul>
        ${lib.concatStringsSep "\n    " (
          lib.mapAttrsToList (name: label: mkLink "https://${name}.${archiveHost}/" label) sites
          ++ [
            (mkLink "https://james.${archiveHost}/blog/" "Blog Cabin (2006 blog)")
            (mkLink "https://james.${archiveHost}/JamesSchneider.com/Voice.html" "jsair.net")
            (mkLink "https://james.${archiveHost}/JamesSchneider.com/All_My_Presidents.html" "allmypresidents.com")
          ]
        )}
      </ul>
    </body>
    </html>
  '';
in
{
  imports = [ ../../modules/nixos/nginx.nix ];

  coreNginx = {
    enable = true;
    openFirewall = true;
    domain = {
      inherit (archivalDomain) core internalSubDomain;
    };

    proxies = lib.mapAttrs (_: _: {
      backend = "127.0.0.1:8090";
      internal = true;
      websockets = true;
    }) sites;
  };

  coreAcme.certs.${archiveHost}.primaryDomain.wildcard = true;

  # Index page linking all the archived sites
  services.nginx.virtualHosts.${archiveHost} = withInternalOnly {
    useACMEHost = archiveHost;
    forceSSL = true;
    root = indexPage;
  };
}
