{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.assr.syncthing-inhibit-shutdown;
  syncthing = config.services.syncthing;
in
{
  options.assr.syncthing-inhibit-shutdown.enable = lib.mkEnableOption "blocking shutdown and sleep while Syncthing is syncing";

  config = lib.mkIf cfg.enable {
    systemd.services.syncthing-inhibit-shutdown = {
      description = "Block shutdown and sleep while Syncthing is syncing";
      after = [ "syncthing.service" ];
      wants = [ "syncthing.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 ${./syncthing_inhibit_shutdown.py} ${syncthing.configDir}/config.xml http://${syncthing.guiAddress}";
        Restart = "always";
        RestartSec = 60;
      };
    };
  };
}
