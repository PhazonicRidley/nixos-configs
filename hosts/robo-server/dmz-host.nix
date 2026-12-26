# Host side of the DMZ VM: routed TAP + proxy ARP (see docs/network-isolation-plan.md)
{
  inputs,
  lib,
  pkgs,
  wanIface,
  domains,
  ...
}:
let
  tap = "vm-dmz";
  hostV4 = "192.168.20.2";
  vmV4 = "192.168.20.3";
in
{
  imports = [ inputs.microvm.nixosModules.host ];

  microvm.vms.roboserver-dmz = {
    config = import ./dmz-vm;
    specialArgs = { inherit inputs domains; };
  };

  # The only secret the VM gets, handed over at boot (microvm.credentialFiles in ./dmz-vm)
  sops.secrets."dmz/cloudflare-key" = {
    sopsFile = ../../secrets/web.yaml;
    key = "cloudflare/key";
    owner = "microvm"; # QEMU runs as this user
  };

  networking.networkmanager.unmanaged = [ "interface-name:${tap}" ];

  # Runs after the TAP exists and before the VM boots
  systemd.services.dmz-vm-network = {
    description = "Route and proxy ARP for the DMZ VM";
    after = [
      "microvm-tap-interfaces@roboserver-dmz.service"
      "network-online.target"
    ];
    wants = [ "network-online.target" ];
    requires = [ "microvm-tap-interfaces@roboserver-dmz.service" ];
    partOf = [ "microvm@roboserver-dmz.service" ];
    before = [ "microvm@roboserver-dmz.service" ];
    requiredBy = [ "microvm@roboserver-dmz.service" ];
    path = [ pkgs.iproute2 ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      ip route replace ${vmV4}/32 dev ${tap} src ${hostV4}
      ip neigh replace proxy ${vmV4} dev ${wanIface}
    '';
    postStop = ''
      ip neigh del proxy ${vmV4} dev ${wanIface} || true
    '';
  };

  # mkBefore: DOCKER-USER must exist before any rule uses it. At boot this script runs
  # before Docker, and it aborts on the first error (leaving the firewall half set up).
  networking.firewall.extraCommands = lib.mkBefore ''
    iptables -N DOCKER-USER 2>/dev/null || true
    ip6tables -N DOCKER-USER 2>/dev/null || true

    # VM -> host: replies only
    iptables -I nixos-fw 1 -i ${tap} -j DROP
    iptables -I nixos-fw 1 -i ${tap} -s ${vmV4} -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    ip6tables -I nixos-fw 1 -i ${tap} -j DROP

    # Forwarded traffic to and from the VM
    iptables -N dmz-vm 2>/dev/null || iptables -F dmz-vm
    iptables -A dmz-vm -i ${tap} ! -s ${vmV4} -j DROP
    iptables -A dmz-vm -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    iptables -A dmz-vm -i ${tap} ! -o ${wanIface} -j DROP
    for net in 10.0.0.0/8 100.64.0.0/10 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16; do
      iptables -A dmz-vm -i ${tap} -d "$net" -j DROP
    done
    iptables -A dmz-vm -i ${tap} -j ACCEPT
    iptables -A dmz-vm -i ${wanIface} -o ${tap} -p tcp --dport 443 -j ACCEPT
    iptables -A dmz-vm -j DROP

    # DOCKER-USER runs before Docker's own forwarding rules. FORWARD covers the time
    # before Docker has started, when nothing jumps to DOCKER-USER yet.
    for chain in FORWARD DOCKER-USER; do
      for dir in -i -o; do
        iptables -C "$chain" "$dir" ${tap} -j dmz-vm 2>/dev/null || iptables -I "$chain" "$dir" ${tap} -j dmz-vm
        ip6tables -C "$chain" "$dir" ${tap} -j DROP 2>/dev/null || ip6tables -I "$chain" "$dir" ${tap} -j DROP
      done
    done
  '';
}
