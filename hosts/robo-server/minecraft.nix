{
  domains,
  lib,
  ...
}:
let
  mcPath = "/home/phazonic/camdrive/minecraft";
  modrinthMods = [
    "fabric-api"
    "lithium"
    "ferrite-core"
    "servercore"
    "essentialhomes"
  ];

  servers = {
    whalefall = {
      port = 25566;
      env = {
        ENABLE_WHITELIST = "TRUE";    # white-list=true
        ENFORCE_WHITELIST = "TRUE";   # kick players removed from the list while online
        TYPE = "FABRIC";
        MODRINTH_PROJECTS = lib.concatStringsSep "," modrinthMods;
        # VERSION_FROM_MODRINTH_PROJECTS = "TRUE";
        VERSION = "26.4";
        MODRINTH_DOWNLOAD_DEPENDENCIES = "required";
        MOTD = "§cC§6l§eo§aw§bn §9B§de§ch§6a§ev§ai§bo§9r";
      };
    };
  };

  mkServer = name: s: {
    image = "itzg/minecraft-server";
    ports = [ "127.0.0.1:${toString s.port}:25565" ];
    environment = {
      EULA = "TRUE";
      INIT_MEMORY = "2G";
      MAX_MEMORY = "6G";
      OPS = "PhazonicRidley";
    } // s.env;
    volumes = [ "${mcPath}/${name}:/data" ];
  };
in
{
  networking.firewall.allowedTCPPorts = [ 25565 ];

  virtualisation.oci-containers.containers = {
    "mc-whalefall" = mkServer "whalefall" servers.whalefall;
    mc-router = {
      image = "itzg/mc-router";
        extraOptions = [ "--network=host" ];   # listens on host :25565
        environment.MAPPING =  lib.concatStringsSep "," [
            "mc.${domains.com}=127.0.0.1:${toString servers.whalefall.port}"
            "192.168.20.2=127.0.0.1:${toString servers.whalefall.port}"
        ];
        dependsOn = map (n: "mc-${n}") (builtins.attrNames servers);
    };
  };

  systemd.tmpfiles.rules =
    map (n: "d ${mcPath}/${n} 0750 1000 1000 -") (builtins.attrNames servers);
   # Don't start game servers before the drive is mounted
  systemd.services = lib.mapAttrs' (name: _:
    lib.nameValuePair "podman-mc-${name}" {
      unitConfig.RequiresMountsFor = [ "${mcPath}/${name}" ];
    }) servers;
}