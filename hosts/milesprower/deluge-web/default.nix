{ pkgs, config, ... }:
let
  retronas_ip = "192.168.69.69";
  retronas_port = 58846;
in
{
  sops.secrets."deluge-pass".sopsFile = ../../../secrets/retronas.yaml;

  # Rendered at activation so the password never lands in the nix store
  sops.templates."deluge-hostlist.conf" = {
    file = pkgs.replaceVars ./hostlist.conf {
      inherit retronas_ip;
      retronas_port = toString retronas_port;
      retronas_deluge_password = config.sops.placeholder."deluge-pass";
    };
    owner = "delugeweb";
    restartUnits = [ "delugeweb.service" ];
  };

  users.users.delugeweb = {
    isSystemUser = true;
    group = "delugeweb";
    home = "/var/lib/delugeweb";
    createHome = true;
  };
  users.groups.delugeweb = { };

  systemd.services.delugeweb = {
    description = "Deluge BitTorrent WebUI";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];
    # Deluge rewrites hostlist.conf on load, so it needs a writable copy
    preStart = ''
      install -D -m 0600 ${config.sops.templates."deluge-hostlist.conf".path} \
        /var/lib/delugeweb/.config/deluge/hostlist.conf
    '';
    serviceConfig = {
      User = "delugeweb";
      Group = "delugeweb";
      StateDirectory = "delugeweb";
      ExecStart = "${pkgs.deluge}/bin/deluge-web --do-not-daemonize --config /var/lib/delugeweb/.config/deluge --port 8112";
      Restart = "on-failure";
    };
  };

  networking.firewall.allowedTCPPorts = [ 8112 ];
}
