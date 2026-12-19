{ config, lib, ... }:
let
  domainData = lib.types.submodule (
    { ... }:
    {
      options = {
        domain = lib.mkOption {
          type = config.customLib.types.domain;
          description = ''
            A domain to make a cert for.
          '';
        };

        wildcard = lib.mkOption {
          type = lib.types.bool;
          description = ''
            If true, all subdomains will be included in the cert ie *.example.com instead of just example.com
          '';
          default = false;
        };

        extraSubdomains = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          description = ''
            Extra subdomain fragments that should be included with a given cert, only is used if wildcard is false
          '';
          default = [ ];
        };
      };
    }
  );

  certType = lib.types.submodule (
    { name, ... }:
    {
      options = {
        primaryDomain = lib.mkOption {
          type = domainData;
          description = ''
            The primary domain that should be used for the cert.
            domain.core defaults to this cert's name, so it only needs setting when they differ.
            If wildcard is true, includes *.domain.com as an extraDomain.
            If its not true, includes all subdomains listed explicitly within domainData.
          '';
        };

        extraDomains = lib.mkOption {
          type = lib.types.listOf domainData;
          description = ''
            Extra domains that are to be included with a given cert. Duplicate names are removed.
            If a wildcard is active for one of these, both domain and its wildcards will be active
            (explicit subdomain fragments will be ignored for that extra domain)
          '';
          default = [ ];
        };
      };

      # The cert's name is what useACMEHost refers to, so default its domain to match
      config.primaryDomain.domain.core = lib.mkDefault name;
    }
  );

  cfg = config.coreAcme;

  namesFor =
    d:
    let
      base = d.domain.core;
    in
    if d.wildcard then [ "*.${base}" ] else map (sub: "${sub}.${base}") d.extraSubdomains;

  mkCert = cert: {
    domain = cert.primaryDomain.domain.core;
    extraDomainNames = lib.unique (
      namesFor cert.primaryDomain ++ lib.concatMap (d: [ d.domain.core ] ++ namesFor d) cert.extraDomains
    );

    # Nginx specific stuff
    group = lib.mkIf config.services.nginx.enable config.services.nginx.group;
    reloadServices = lib.mkIf config.services.nginx.enable [ "nginx" ];
    dnsResolver = "1.1.1.1:53";
  };
in
{
  imports = [
    ../../utils/types.nix
    ./dreamhost
  ];
  options.coreAcme = {
    enable = lib.mkEnableOption "ACME certs for this host, solved through DreamHost DNS-01";

    defaultsEmail = lib.mkOption {
      type = lib.types.str;
      default = "ma13hew@gmail.com";
      description = "Email for the Let's Encrypt account (expiry and account notices).";
    };

    defaultsServer = lib.mkOption {
      type = lib.types.str;
      default = "https://acme-v02.api.letsencrypt.org/directory";
      description = "ACME directory URL of the certificate authority (Let's Encrypt production by default).";
    };

    certs = lib.mkOption {
      type = lib.types.attrsOf certType;
      default = { };
      description = ''
        Certs to issue, by name. The name is the security.acme.certs entry, which is
        what nginx's useACMEHost refers to.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Solve DNS-01 for these certs through DreamHost (see ./dreamhost)
    dreamhostAcme.certs = builtins.attrNames cfg.certs;

    security.acme = {
      acceptTerms = true;
      defaults = {
        email = cfg.defaultsEmail;
        server = cfg.defaultsServer;
      };

      certs = lib.mapAttrs (_: v: mkCert v) cfg.certs;
    };
  };
}
