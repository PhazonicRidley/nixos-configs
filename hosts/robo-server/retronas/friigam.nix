# Mounts friigam's share read-only over Tailscale. Files are cached locally as
# they're read, and the least recently used ones go when the cache is full.
{
  config,
  pkgs,
  ...
}:
let
  mountPoint = "/mnt/friigam";
  dataDrive = "/home/phazonic/camdrive";
  password = config.sops.secrets."friigam-smb-user";
in
{
  sops.secrets."friigam-smb-user" = {
    sopsFile = ../../../secrets/retronas.yaml;
    restartUnits = [ "friigam-mount.service" ];
  };

  systemd.services.friigam-mount = {
    description = "Mount friigam's games";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [
      "network-online.target"
      "tailscaled.service"
      "dnsmasq.service"
    ];
    unitConfig.RequiresMountsFor = dataDrive;
    startLimitIntervalSec = 0; # keep retrying while friigam is offline
    path = with pkgs; [
      rclone
      fuse3
    ];

    # Defines a remote called "friigam" without a config file
    environment = {
      RCLONE_CONFIG = "/dev/null";
      RCLONE_CONFIG_FRIIGAM_TYPE = "smb";
      RCLONE_CONFIG_FRIIGAM_HOST = "nas.int.friigam.com";
      RCLONE_CONFIG_FRIIGAM_USER = "proxy-smb";
    };

    serviceConfig = {
      Type = "notify";
      LoadCredential = "password:${password.path}";
      ExecStop = "${pkgs.fuse3}/bin/fusermount3 -u ${mountPoint}";
      Restart = "on-failure";
      RestartSec = 30;
    };

    script = ''
      # Left behind if rclone crashed
      fusermount3 -uz ${mountPoint} 2>/dev/null || true
      mkdir -p ${mountPoint}

      # rclone only takes the password in its own scrambled form
      RCLONE_CONFIG_FRIIGAM_PASS=$(rclone obscure - < "$CREDENTIALS_DIRECTORY/password")
      export RCLONE_CONFIG_FRIIGAM_PASS

      # 1000 is phazonic here and debian in the VM
      exec rclone mount friigam:friigams ${mountPoint} \
        --read-only \
        --allow-other \
        --uid 1000 \
        --gid 1000 \
        --umask 022 \
        --cache-dir ${dataDrive}/friigam-cache \
        --vfs-cache-mode full \
        --vfs-cache-max-size 200G \
        --vfs-cache-min-free-space 100G \
        --vfs-cache-max-age 8760h \
        --vfs-read-ahead 1G \
        --dir-cache-time 12h
    '';
  };
}
