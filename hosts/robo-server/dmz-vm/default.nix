{ pkgs, ... }:
let
  vmUser = "qemu";
in
{
  imports = [
    ./services.nix
    ./nginx.nix
  ];

  networking.hostName = "roboserver-dmz";
  microvm = {
    # Cloudflare origin cert key, decrypted by the host (sops.secrets in ../dmz-host.nix)
    credentialFiles.cloudflare-key = "/run/secrets/dmz/cloudflare-key";

    vcpu = 8; # idle vCPUs cost nothing
    mem = 5120; # ceiling, not a reservation, once balloon is on
    balloon = true; # also enables free page reporting (QEMU / cloud-hypervisor / crosvm)
    # deflateOnOOM = true;   # default
    # hotplugMem / hotpluggedMem: virtio-mem, to raise the ceiling at runtime (manual)
    shares = [
      {
        tag = "ro-store";
        source = "/nix/store";
        mountPoint = "/nix/.ro-store";
        proto = "virtiofs";
        readOnly = true;
      }
      {
        tag = "ce-compilers";
        source = "/home/phazonic/camdrive/godbolt";
        mountPoint = "/opt/compiler-explorer";
        proto = "virtiofs";
        readOnly = true;
      }
      {
        tag = "ce-config";
        source = "/home/phazonic/compiler_explorer/etc-config";
        mountPoint = "/srv/ce/etc-config";
        proto = "virtiofs";
        readOnly = true;
      }
    ];

    # Disk images in /var/lib/microvms/roboserver-dmz on the host. Everything else in the VM is in RAM.
    volumes = [
      {
        image = "docker.img";
        mountPoint = "/var/lib/docker";
        size = 20480;
      }
      {
        image = "ce-storage.img"; # saved short links
        mountPoint = "/srv/ce/storage-data";
        size = 256;
      }
      {
        image = "ssh-keys.img"; # keeps the VM's SSH identity across restarts
        mountPoint = "/var/lib/ssh-keys";
        size = 64;
      }
    ];

    interfaces = [
      {
        type = "tap";

        # interface name on the host
        id = "vm-dmz";

        mac = "02:00:00:00:00:01";
        tap.vhost = true;
      }
    ];

  };

  networking.useNetworkd = true;
  networking.useDHCP = false;
  networking.firewall.allowedTCPPorts = [ 443 ];
  systemd.network.networks."10-dmz" = {
    matchConfig.MACAddress = "02:00:00:00:00:01";
    address = [ "192.168.20.3/32" ];
    routes = [
      {
        Gateway = "192.168.20.2";
        GatewayOnLink = true;
      }
    ];
    networkConfig = {
      DNS = [
        "9.9.9.9"
        "1.1.1.1"
      ];
      IPv6AcceptRA = false;
      LinkLocalAddressing = "no";
    };
  };

  time.timeZone = "America/Los_Angeles";
  i18n.defaultLocale = "en_US.UTF-8";

  programs.zsh.enable = true;

  environment.systemPackages = with pkgs; [
    vim
    wget
    tcpdump
    dnsutils
    docker
    htop
  ];

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    hostKeys = [
      {
        type = "ed25519";
        path = "/var/lib/ssh-keys/ssh_host_ed25519_key";
      }
    ];
  };

  users.users."${vmUser}" = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINgFpBjoDEVwG25M8hHf10tzJXKRfnKLC/2o3nqr9d61 phazonic@Xiao"
    ];
  };
  # Key-only user with no password to give sudo
  security.sudo.wheelNeedsPassword = false;

  # Home is empty on every boot; without a .zshrc, zsh opens its setup wizard at login
  systemd.tmpfiles.rules = [ "f /home/${vmUser}/.zshrc 0644 ${vmUser} users -" ];

  system.stateVersion = "27.05";
}
