# Reverse proxies served by MilesPrower: name -> backend address (host[:port]).
# Each entry becomes https://<name>.int.<domain>; RoboServer's DNS points all of
# *.int.<domain> at MilesPrower (see hosts/robo-server/dns.nix).
#
# These live here (not on RoboServer) because RoboServer is internet-exposed and
# must not be able to open connections into the trusted LAN; whoever terminates
# TLS sees the decrypted traffic, so the proxy has to be as trusted as the backend.
let
  printerEnv = ''
    proxy_read_timeout 1h;      # keep the websocket alive while idle
    proxy_request_buffering off;  # stream large G-code uploads
  '';
in
{
  ha = {
    backend = "192.168.128.205";
    extraConfig = "";
    user = "root";
  };

  # Printers
  voron2 = {
    backend = "192.168.128.190";
    extraConfig = printerEnv;
    user = "pi";
  };
  trident = {
    backend = "192.168.128.156";
    extraConfig = printerEnv;
    user = "pi";
  };
  snapmaker = {
    backend = "192.168.128.220";
    extraConfig = printerEnv;
    user = "lava";
  };

}
