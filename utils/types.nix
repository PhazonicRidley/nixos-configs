{
  lib,
  ...
}:
let
  inherit (lib) types mkOption;

  _argsType = types.submodule (
    { ... }: {
      options = {
        type = mkOption { type = types.optionType; };
        name = mkOption { type = types.str; };
        data = mkOption {
          type = types.attrsOf types.anything;
          default = { };
        };
      };
    }
  );

  checkType =
    loc: type: args:
    (lib.mergeDefinitions loc type [
      {
        file = builtins.head loc;
        value = args;
      }
    ]).mergedValue;

  checkArgsType = checkType [ "mkTypeBase" "args" ] (types.listOf _argsType);

  mkTypeBase =
    argList:
    types.submodule (
      { ... }: {
        options = lib.listToAttrs (
          map (
            {
              type,
              data,
              name,
            }:
            lib.nameValuePair name (mkOption ({ inherit type; } // data))
          ) (checkArgsType argList)
        );
      }
    );
in
{
  options.customLib = {
    types = mkOption {
      type = types.attrsOf types.raw;
      readOnly = true;
      internal = true;
      description = "Shared option types for custom modules.";
    };

    checkType = mkOption {
      type = types.raw;
      internal = true;
      readOnly = true;
      description = ''
        checkType loc type value: check `value` against `type` and return the merged
        value (defaults applied). Throws an error naming `loc` if it doesn't match.
        Ex: checkType [ "myModule" "foo" ] types.int 42
      '';
    };
  };

  config.customLib = {
    inherit checkType;

    types = {
      domain = mkTypeBase [
        {
          name = "core";
          type = types.str;
          data = {
            description = ''
              The core domain URL. Typically will be second level and tld, could be a subdomain as well. Assumed to a well formed domain.
              Ex: example.com
            '';
          };
        }
        {
          name = "internalSubDomain";
          type = types.str;
          data = {
            default = "int";
            description = ''
              The internal subdomain used for sites intended to be inside an intranet.
              ie: *.int.example.com
            '';
          };
        }
      ];

      proxy = mkTypeBase [
        {
          name = "backend";
          type = types.str;
          data = {
            description = ''
              Address of the service being proxied, as host[:port].
              Ex: 192.168.128.205 or 127.0.0.1:8080
            '';
          };
        }
        {
          name = "internal";
          type = types.bool;
          data = {
            default = false;
            description = ''
              Whether this proxy is internal-only (opt in).
              true: <name>.<domain.internalSubDomain>.<domain.core>, and only clients in
              coreNginx.internalSources may connect (everyone else gets 403).
              false: <name>.<domain.core>, open to everyone.
              With tls = "lanCert" the host name is always <name>.<coreNginx.lanDomain>,
              but the access restriction still follows this option.
            '';
          };
        }
        {
          name = "tls";
          type = types.enum [
            "acme"
            "cloudflare"
            "lanCert"
          ];
          data = {
            default = "acme";
            description = ''
              Where the TLS certificate comes from.
              acme: real domains, with the ACME wildcard cert for the proxy's parent domain
              (<domain.internalSubDomain>.<domain.core> if internal, else <domain.core>).
              cloudflare: the Cloudflare origin cert from coreNginx.cloudflare.
              lanCert: served at <name>.<coreNginx.lanDomain> with the internal LAN CA cert
              from coreNginx.lanCert, over HTTP and HTTPS. `internal` only controls access here.
            '';
          };
        }
        {
          name = "websockets";
          type = types.bool;
          data = {
            default = false;
            description = "Whether to pass websocket upgrades through to the backend (opt in).";
          };
        }
        {
          name = "extraConfig";
          type = types.lines;
          data = {
            default = "";
            description = "Extra nginx directives for this proxy's server block.";
          };
        }
        {
          name = "subdomainOverride";
          type = types.nullOr types.str;
          data = {
            description = ''
              Overwrites subdomain from key of vhost. Should only be used if for some reason the key this proxy is assigned to cannot be the subdomain.
            '';
            default = null;
          };
        }
        {
          name = "domainOverride";
          type = types.nullOr types.str;
          data = {
            description = ''
              Domain to serve this proxy under instead of coreNginx.domain.core. The internal
              subdomain is still added when internal = true. Ignored when tls = "lanCert",
              which always uses coreNginx.lanDomain.
              Ex: example.xyz
            '';
            default = null;
          };
        }
      ];
    };
  };
}
