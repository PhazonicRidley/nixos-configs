# Daily copy of libhal's conan recipes from JFrog to our own server (./conan.nix).
# By hand: sudo conan-sync --dry-run 'libhal*'   (see conan-sync --help)
{ pkgs, lib, ... }:
let
  # Also copy prebuilt packages (about 20 GB for the first copy, into /var/conan/data)
  prebuilt = true;

  # JFrog also carries most of ConanCenter, so only take what libhal needs
  packages = [
    "libhal*"
    "arm-gnu-toolchain"
    "async_context"
    "boost-ext-ut"
    "cmake-modules-toolchain"
    "llvm-toolchain"
    "multiarch-gnu-toolchain"
    "prebuilt-picolibc"
    "scatter_span"
    "strong_ptr"
  ];

  conan-sync = pkgs.writers.writePython3Bin "conan-sync" { doCheck = false; } ./conan-sync.py;
in
{
  environment.systemPackages = [ conan-sync ];

  systemd.services.conan-sync = {
    description = "Copy missing libhal conan packages from JFrog";
    after = [
      "docker-conan_server.service"
      "network-online.target"
    ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      PrivateTmp = true;
      # Our server's own config, which holds the login needed to upload to it
      LoadCredential = "server.conf:/var/conan/server.conf";
    };
    script = ''
      exec ${lib.getExe conan-sync} --server-conf "$CREDENTIALS_DIRECTORY/server.conf" \
        ${lib.optionalString prebuilt "--prebuilt"} ${lib.escapeShellArgs packages}
    '';
  };

  systemd.timers.conan-sync = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "daily";
      RandomizedDelaySec = "1h";
      Persistent = true; # catch up if Aria was off
    };
  };
}
