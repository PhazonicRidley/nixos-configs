{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.coreNginx;

  # Serve a vhost with the Cloudflare origin cert
  withCloudflareConfigs =
    attr:
    lib.mkMerge [
      {
        forceSSL = true;
        sslCertificate = cfg.cloudflare.certificate;
        sslCertificateKey = cfg.cloudflare.certificateKey;
      }
      attr
    ];

  # Serve a vhost with the internal LAN CA cert (*.<lanDomain>), over both HTTP and HTTPS
  withInternalCert =
    attr:
    lib.mkMerge [
      (lib.mapAttrs (_: lib.mkForce) {
        enableACME = false;
        useACMEHost = null;
        forceSSL = false;
        addSSL = true;
        sslCertificate = cfg.lanCert.certificate;
        sslCertificateKey = cfg.lanCert.certificateKey;
      })
      attr
    ];

  # nginx serves whatever vhost the client names, regardless of DNS, so internal vhosts
  # on an internet-reachable host must check the source address themselves.
  internalOnlyConfig =
    lib.concatMapStrings (src: "allow ${src};\n") cfg.internalSources + "deny all;\n";

  # Restrict a vhost to cfg.internalSources (anything else gets 403)
  withInternalOnly =
    attr:
    lib.mkMerge [
      { extraConfig = internalOnlyConfig; }
      attr
    ];

  mkProxyHost =
    name: proxy:
    let
      subdomain = if proxy.subdomainOverride != null then proxy.subdomainOverride else name;
      domain = if proxy.domainOverride != null then proxy.domainOverride else cfg.domain.core;
      parent =
        if proxy.tls == "lanCert" then
          cfg.lanDomain
        else if proxy.internal then
          "${cfg.domain.internalSubDomain}.${domain}"
        else
          domain;

      vhost = {
        useACMEHost = if proxy.tls == "acme" then parent else null;
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://${proxy.backend}";
          proxyWebsockets = proxy.websockets;
        };
        inherit (proxy) extraConfig;
      };

      withTls =
        {
          acme = lib.id;
          cloudflare = withCloudflareConfigs;
          lanCert = withInternalCert;
        }
        .${proxy.tls};

      # Internal proxies only accept clients from cfg.internalSources
      withAccess = if proxy.internal || proxy.tls == "lanCert" then withInternalOnly else lib.id;
    in
    lib.nameValuePair "${subdomain}.${parent}" (withAccess (withTls vhost));
in
{
  imports = [
    ../../utils/types.nix
    ./acme.nix
  ];
  options.coreNginx = {
    enable = lib.options.mkEnableOption "Base Nginx for all servers";

    package = lib.options.mkPackageOption pkgs "nginx" { };

    domain = lib.options.mkOption {
      type = config.customLib.types.domain;
    };

    lanDomain = lib.options.mkOption {
      type = lib.types.str;
      description = ''
        Private LAN domain, served with the internal LAN CA cert (tls = "lanCert").
        Ex: example.lan
      '';
    };

    internalSources = lib.options.mkOption {
      type = lib.types.listOf lib.types.str;
      # Port-forwarded traffic keeps the real client IP, and there is no real_ip config,
      # so $remote_addr can't be spoofed via headers.
      default = [
        "127.0.0.1"
        "::1"
        "192.168.0.0/16" # LAN + VLANs; Tailscale subnet-router traffic arrives SNATed from MilesPrower
        "10.177.0.0/16" # Parents' site over Meraki Auto VPN (not seen by Tailscale; restrict via Meraki site-to-site firewall)
        "100.64.0.0/10" # Tailscale v4
        "fd7a:115c:a1e0::/48" # Tailscale v6
        "fdbe:a276:cdec::/48" # LAN ULA
        "2600:1700:65a3:700::/60" # AT&T-delegated GUA prefix (MilesPrower sources from it); update if AT&T changes it
      ];
      description = ''
        Addresses/CIDRs allowed by withInternalOnly (and so by internal proxies).
        Everything else is denied; an empty list blocks every client.
        Setting this on a host replaces the whole default list.
      '';
    };

    openFirewall = lib.options.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open TCP 80 and 443 on all interfaces.";
    };

    rejectUnknownHosts = lib.options.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Add a default "_" vhost that drops requests for names this host doesn't serve:
        HTTPS handshakes are rejected (no cert is shown) and HTTP gets 444.
      '';
    };

    cloudflare = {
      certificate = lib.options.mkOption {
        type = lib.types.path;
        default = ../../certs/cloudflare-cert.pem;
        defaultText = lib.literalExpression "../../certs/cloudflare-cert.pem";
        description = "Cloudflare origin certificate, used when tls = \"cloudflare\".";
      };
      certificateKey = lib.options.mkOption {
        type = lib.types.str;
        default = config.sops.secrets."cloudflare/key".path;
        defaultText = lib.literalExpression ''config.sops.secrets."cloudflare/key".path'';
        description = "Path to the Cloudflare origin certificate's key, used when tls = \"cloudflare\".";
      };
    };

    lanCert = {
      certificate = lib.options.mkOption {
        type = lib.types.path;
        default = ../../certs/wildcard-internal-lan.crt;
        defaultText = lib.literalExpression "../../certs/wildcard-internal-lan.crt";
        description = "Internal LAN CA wildcard certificate, used when tls = \"lanCert\".";
      };
      certificateKey = lib.options.mkOption {
        type = lib.types.str;
        default = config.sops.secrets."lan-cert/key".path;
        defaultText = lib.literalExpression ''config.sops.secrets."lan-cert/key".path'';
        description = "Path to the LAN certificate's key, used when tls = \"lanCert\".";
      };
    };

    proxies = lib.options.mkOption {
      type = lib.types.attrsOf config.customLib.types.proxy;
      default = { };
      description = ''
        Reverse proxies, by name. By default each entry is public, served at
        https://<name>.<domain.core> with the ACME cert for <domain.core>. Set
        internal = true for <name>.<domain.internalSubDomain>.<domain.core>, restricted to
        internalSources; see the proxy type's internal and tls options.
      '';
    };

    helpers = lib.options.mkOption {
      type = lib.types.attrsOf lib.types.raw;
      readOnly = true;
      internal = true;
      description = ''
        Vhost helpers for hand-written services.nginx.virtualHosts entries:
        withCloudflareConfigs, withInternalCert, withInternalOnly.
        Each takes a vhost attrset and returns a mkMerge, so they can be nested.
      '';
    };
  };

  config = lib.mkMerge [
    {
      coreNginx.helpers = {
        inherit withCloudflareConfigs withInternalCert withInternalOnly;
      };
    }

    (lib.mkIf cfg.enable {
      coreAcme.enable = true;

      services.nginx = {
        enable = true;
        package = cfg.package;

        recommendedProxySettings = lib.mkDefault true;
        recommendedTlsSettings = lib.mkDefault true;
        recommendedOptimisation = lib.mkDefault true;
        recommendedGzipSettings = lib.mkDefault true;

        virtualHosts = lib.mkMerge [
          (lib.mapAttrs' mkProxyHost cfg.proxies)

          # Drop requests for names we don't serve
          (lib.mkIf cfg.rejectUnknownHosts {
            "_" = {
              default = lib.mkDefault true;
              rejectSSL = lib.mkDefault true;
              locations."/".return = lib.mkDefault 444;
            };
          })
        ];
      };

      networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [
        80
        443
      ];
    })
  ];
}
