{
  ...
}:
let
  archivalDomain = "archive.jamesschneider.com";
  serverV4 = "10.177.20.3";
  serverV6 = "fdbe:a276:cdec:7720::3";
in
{
  services.dnsmasq = {
    enable = true;
    settings = {
      server = [
        "9.9.9.9"
        "1.1.1.1"
        "2620:fe::fe"
        "2606:4700:4700::1111"
      ];

      address = [
        "/${archivalDomain}/${serverV4}"
        "/${archivalDomain}/${serverV6}"
      ];

      local = [
        "/${archivalDomain}/"
      ];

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
