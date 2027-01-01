{
  lib,
  domains,
  ...
}:
let
  com = domains.com;
  serverV4 = "192.168.20.2";
  serverV6 = "fdbe:a276:cdec:9120::2";

  # MilesPrower serves everything internal
  milesProwerV4 = "192.168.67.4";
  milesProwerV6 = "fdbe:a276:cdec:9167::4";

  # Names that resolve to RoboServer (A + AAAA). Subdomains are included, and the most
  # specific name wins.
  serverNames = [
    "mc.${com}"
  ];

  # Names that resolve to MilesPrower's nginx (A + AAAA)
  milesNames = [
    "int.${com}"
    "sh"
    "lan" # *.phazonic.lan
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
        ++ lib.concatMap (name: [
          "/${name}/${milesProwerV4}"
          "/${name}/${milesProwerV6}"
        ]) milesNames
        ++ [
          "/att/192.168.1.254"
          "/retronas/192.168.69.69"
          "/archive.jamesschneider.com/10.177.20.3"
        ];

      # att has no IPv6 address, so answer its AAAA queries locally (empty answer) instead of forwarding upstream.
      # The MilesPrower names have both; this keeps any other query type for them from going upstream.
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
