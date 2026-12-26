{ ... }:

{

  virtualisation.oci-containers = {
    backend = "docker";
    containers."ce" = {
      image = "compiler-explorer:current";
      pull = "never"; # it's local, don't try a registry
      ports = [ "127.0.0.1:10240:10240" ];
      volumes = [
        "/opt/compiler-explorer:/opt/compiler-explorer:ro"
        "/srv/ce/etc-config:/opt/compiler-explorer-code/etc/config:ro"
        "/srv/ce/storage-data:/opt/compiler-explorer-code/lib/storage/data"
      ];
      # nsjail needs the first two to sandbox compilers
      extraOptions = [
        "--privileged"
        "--cgroupns=host"
        "--tmpfs=/opt/compiler-explorer/jansi-tmp:mode=1777"
      ];
    };
  };
}
