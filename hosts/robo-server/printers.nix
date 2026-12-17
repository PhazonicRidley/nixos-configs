{ domains, lib }:
let
  printers = {
    voron2 = "192.168.128.190";
    trident = "192.168.128.156";
    snapmaker = "192.168.128.220";
  };

  mkPrinterHost = name: ip: {
    name = "${name}.int.${domains.com}";
    value = {
      useACMEHost = "int.${domains.com}";
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://${ip}"; # the Pi's nginx, which already fronts Moonraker + webcam
        proxyWebsockets = true; # Moonraker's /websocket
        extraConfig = ''
          proxy_read_timeout 1h;      # keep the websocket alive while idle
          proxy_request_buffering off;  # stream large G-code uploads
        '';
      };
    };
  };
in
lib.mapAttrs' mkPrinterHost printers
