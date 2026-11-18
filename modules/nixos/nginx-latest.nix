# nginx mainline 1.31.9, ahead of nixpkgs' nginxMainline. Switch back to
# pkgs.nginxMainline once nixpkgs catches up.
{ pkgs, ... }:
{
  # The wrapper keeps `.override` working, which the nginx module relies on.
  # The arguments mirror nginxMainline in nixpkgs' all-packages.nix.
  services.nginx.package = pkgs.callPackage (
    { callPackage, ... }@args:
    callPackage (pkgs.path + "/pkgs/servers/http/nginx/generic.nix") args {
      version = "1.31.9";
      hash = "sha256-oRxe7uLiV/RHjw5kn4SwBAeH0nfS0+UjOVKqa23LgK0=";
      flavor = "mainline";
    }
  ) {
    openssl = pkgs.openssl_4_1;
    zlib-ng = pkgs.zlib-ng.override { withZlibCompat = true; };
    withPerl = false;
    modules = [ pkgs.nginxModules.moreheaders ];
  };
}
