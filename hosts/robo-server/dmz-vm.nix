{ pkgs, ... }:
let
  vmUser = "qemu";
in
{
  networking.hostName = "roboserver-dmz";
  microvm = {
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
  ];

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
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
