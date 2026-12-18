{
  lib,
  ...
}:
let
  inherit (lib) types mkOption;

  _argsType = types.submodule (
    { ... }: {
      options = {
        type = mkOption { type = types.type; };
        name = mkOption { type = types.str; };
        data = mkOption {
          type = types.attrsOf types.anything;
          default = { };
        };
      };
    }
  );

  checkArgsType =
    args:
    (lib.mergeDefinitions [ "mkTypeBase" "args" ] (types.listOf _argsType) [
      {
        file = "mkTypeBase";
        value = args;
      }
    ]).mergedValue;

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
  config = {
    domains = mkTypeBase [
      {
        name = "core";
        type = types.str;
        data = {
          description = ''
            The core domain URL. Includes the second level and tld of a domain. (If a subdomain is crucial for core usage, can be used for that as well)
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

    nginxVhost = mkTypeBase [

    ];
  };
}
