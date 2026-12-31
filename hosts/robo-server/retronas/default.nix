# RetroNAS VM on the gaming VLAN (see docs/network-isolation-plan.md).
# For now a plain Debian 13 guest; RetroNAS itself is not installed yet.
{
  config,
  pkgs,
  gamingVlanInfo,
  ...
}:
let
  vmName = "retronas";
  vmUser = "retronas"; # host user QEMU runs as
  nasGameDir = "/home/phazonic/camdrive/nas-games"; # a string: a bare path would be copied into the Nix store
  disk = "/var/lib/libvirt/images/${vmName}.qcow2";

  # "generic" has the full Debian kernel; "genericcloud" leaves out drivers.
  # Only used to create the disk: changing it doesn't touch an existing VM.
  debianVersion = "20261217-2695";
  debianImage = pkgs.fetchurl {
    url = "https://cloud.debian.org/images/cloud/trixie/${debianVersion}/debian-13-generic-amd64-${debianVersion}.qcow2";
    hash = "sha512-nxqMH7ykkAcAhqTIFUAKnm2mgVqr4UzIVfKVF3/rUbTSTriL7q/NiXkjH3sFcbA86iZKpKHE644Y/Lz4+5U8lg==";
  };

  # First-boot settings, read by cloud-init from a disk labelled "cidata"
  userData = pkgs.writeText "user-data" ''
    #cloud-config
    ${builtins.toJSON {
      hostname = "${vmName}-vm";
      # Login user is Debian's default, "debian" (key only, passwordless sudo)
      ssh_authorized_keys = config.users.users.phazonic.openssh.authorizedKeys.keys;
      package_update = true;
      packages = [ "qemu-guest-agent" ]; # lets virsh show the VM's IP address
      runcmd = [
        "systemctl start qemu-guest-agent"
        # "games" is the share's name in libvirt-retronas.xml.
        "mkdir -p /data/retronas"
        "echo 'games /data/retronas virtiofs defaults,nofail 0 0' >> /etc/fstab"
        "mount /data/retronas"
      ];
    }}
  '';
  metaData = pkgs.writeText "meta-data" (builtins.toJSON { instance-id = "${vmName}-1"; });
  seed = pkgs.runCommand "${vmName}-seed.iso" { nativeBuildInputs = [ pkgs.cloud-utils ]; } ''
    cloud-localds $out ${userData} ${metaData}
  '';

  # The UUID and MAC must stay the same: libvirt matches the VM by UUID, DHCP by MAC
  domain = pkgs.replaceVars ./libvirt-retronas.xml {
    inherit
      vmName
      disk
      seed
      nasGameDir
      ;
    inherit (gamingVlanInfo) iface;
  };
in
{
  imports = [ ./friigam.nix ];

  virtualisation.libvirtd = {
    enable = true;
    onBoot = "ignore"; # retronas-vm.service starts it, once the VLAN is up
    onShutdown = "shutdown"; # the default saves the VM's RAM to the (nearly full) root disk
    qemu = {
      package = pkgs.qemu_kvm;
      vhostUserPackages = with pkgs; [ virtiofsd ];
      verbatimConfig = ''
        namespaces = []
        user = "${vmUser}"
        group = "${vmUser}"
      '';
    };
  };

  # The VM's interface on the host has the VM's MAC, so a DHCP client here would take its address
  networking.dhcpcd.denyInterfaces = [ "macvtap*" ];

  users.users.${vmUser} = {
    isSystemUser = true;
    group = vmUser;
    description = "Runs the RetroNAS VM's QEMU process";
  };
  users.groups.${vmUser} = { };

  users.users.phazonic.extraGroups = [ "libvirtd" ]; # virsh without sudo

  # Changes to the XML apply the next time the VM is shut down and started.
  systemd.services.retronas-vm = {
    description = "Create and start the RetroNAS VM";
    wantedBy = [ "multi-user.target" ];
    requires = [ "libvirtd.service" ];
    wants = [ "sys-subsystem-net-devices-${gamingVlanInfo.iface}.device" ];
    after = [
      "libvirtd.service"
      "sys-subsystem-net-devices-${gamingVlanInfo.iface}.device"
    ];
    path = [
      config.virtualisation.libvirtd.package
      config.virtualisation.libvirtd.qemu.package
    ];
    environment.LIBVIRT_DEFAULT_URI = "qemu:///system";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      # First run only: the disk is never overwritten afterwards
      if [ ! -e ${disk} ]; then
        mkdir -p -m 0711 "$(dirname ${disk})"
        cp --no-preserve=mode ${debianImage} ${disk}.tmp
        qemu-img resize ${disk}.tmp 10G
        mv ${disk}.tmp ${disk}
      fi

      virsh define --validate ${domain}
      if [ "$(virsh domstate ${vmName})" = "shut off" ]; then
        virsh start ${vmName}
      fi
    '';
  };
}
