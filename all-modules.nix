{ assr, ... }:
{
  # all modules which have an explicit "enable" option to prevent unintended enables for ease of debugging etc
  imports = [
    assr.nixosModules.wlsunset
    ./gtkgreet.nix
    ./tailscale-creds.nix
    ./autoUpgrade-git.nix
    ./laptop.nix
    assr.nixosModules.displaylink
    assr.nixosModules.eduroam
    ./mosh.nix
    ./quaderno-sync.nix
    ./caldav-canvas-gradescope.nix
    ./evolution-canvas-gradescope.nix
    ./backup-caldav
    ./backup-persist-push
    ./power-logger
    ./syncthing-inhibit-shutdown
    ./nmea-static-gps-server
    assr.nixosModules.ocproxy
  ];
}
