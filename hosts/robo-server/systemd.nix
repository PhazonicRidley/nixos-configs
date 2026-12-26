{ pkgs, ... }:
let
  vmUser = "qemu";
in
{

  virtualisation.oci-containers = {
    backend = "docker";
    containers = {
      conan_server = {
        image = "conanio/conan_server:latest";
        ports = [ "9300:9300" ];
        volumes = [ "/var/conan:/root/.conan_server" ];
      };
    };
  };

  systemd.services = {
    retronas = {
      description = "RetroNAS docker-compose stack";
      after = [
        "docker.service"
        "network-online.target"
      ];
      requires = [ "docker.service" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        WorkingDirectory = "/home/phazonic/retronas";
        ExecStart = "${pkgs.docker-compose}/bin/docker-compose start";
        ExecStop = "${pkgs.docker-compose}/bin/docker-compose stop";
      };
    };

    # Run by hand: systemctl start buildCe
    buildCe = {
      description = "Build CE locally on host, then copy it to the DMZ VM";
      after = [
        "docker.service"
        "network-online.target"
      ];
      requires = [ "docker.service" ];
      wants = [
        "network-online.target"
      ];
      path = [
        pkgs.docker
        pkgs.openssh
      ];
      serviceConfig = {
        Type = "oneshot";
        User = "phazonic"; # its SSH key can log in to the VM
        WorkingDirectory = "/home/phazonic/compiler_explorer";
      };
      # The VM gets a new SSH host key on every boot, so don't check or save it
      script = ''
        set -euo pipefail
        vm() {
          ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null ${vmUser}@192.168.20.3 "$@"
        }
        tag=$(date +%m%d%Y)
        docker build -t "compiler-explorer:$tag" -t compiler-explorer:current .
        docker save compiler-explorer:current | vm sudo docker load
        vm sudo systemctl restart docker-ce
        vm sudo docker image prune -f
      '';
    };

  };
}
