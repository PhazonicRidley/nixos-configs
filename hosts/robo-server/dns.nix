{
  lib,
  ...
}:
let
  serverV4 = "192.168.20.2";
  serverV6 = "fdbe:a276:cdec:20::2";

  # MilesPrower serves everything internal (no ULA, so IPv4 only)
  milesProwerV4 = "192.168.67.4";

  # Names that resolve to RoboServer (A + AAAA). Subdomains are included, and the most
  # specific name wins.
  serverNames = [
    "retronas" # RetroNAS itself (file shares); its web UI names are under milesNames
    "retronas.lan"
    "mc.phazonicridley.com"
  ];

  # Names that resolve to MilesPrower's nginx (A only)
  milesNames = [
    "int.phazonicridley.com"
    "sh"
    "lan" # phazonic.lan, ca.phazonic.lan, retronas.phazonic.lan
    "internal"
  ];
in
{
  # DNS server
  services.dnsmasq = {
    enable = true;
    settings = {
      server = [
        "9.9.9.9"
        "1.1.1.1"
        "2620:fe::fe"
        "2606:4700:4700::1111"
      ];

      address =
        lib.concatMap (name: [
          "/${name}/${serverV4}"
          "/${name}/${serverV6}"
        ]) serverNames
        ++ map (name: "/${name}/${milesProwerV4}") milesNames
        ++ [
          "/att/192.168.1.254"
        ];

      # att has no IPv6 address, so answer its AAAA queries locally (empty answer) instead of forwarding upstream.
      # Same for the MilesPrower names.
      local = [
        "/att/"
      ]
      ++ map (name: "/${name}/") milesNames;

      listen-address = [
        "127.0.0.1"
        "::1"
        serverV4
        serverV6
      ];
      bind-dynamic = true;
    };
  };
}
