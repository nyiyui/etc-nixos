{ config, ... }:
let
  certDomain = "${config.networking.hostName}.tailcbbed9.ts.net";
  certFile = "/var/lib/hass/tailscale.crt";
  keyFile = "/var/lib/hass/tailscale.key";
in
{
  services.tailscale.permitCertUid = "hass";

  systemd.services.hass-tailscale-cert = {
    after = [ "tailscale-online.target" ];
    requires = [ "tailscale-online.target" ];
    before = [ "home-assistant.service" ];
    unitConfig.StartLimitIntervalSec = 0;
    wantedBy = [ "home-assistant.service" ];
    serviceConfig = {
      Type = "oneshot";
      User = "hass";
      Group = "hass";
      ExecStart = "${config.services.tailscale.package}/bin/tailscale cert --cert-file ${certFile} --key-file ${keyFile} ${certDomain}";
      Restart = "on-failure";
      RestartSec = "1min";
      RestartSteps = 3;
      RestartMaxDelaySec = "1d";
    };
  };

  systemd.timers.hass-tailscale-cert = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # https://letsencrypt.org/docs/integration-guide/: "at least twice a day", "at a randomized second during the day"
      OnCalendar = "*-*-* 00,12:00:00";
      AccuracySec = "1s";
      RandomizedDelaySec = "12h";
      FixedRandomDelay = true;
      Persistent = true;
    };
  };

  systemd.paths.hass-tailscale-cert-changed = {
    wantedBy = [ "paths.target" ];
    pathConfig.PathChanged = certFile;
  };

  systemd.services.hass-tailscale-cert-changed.serviceConfig = {
    Type = "oneshot";
    ExecStart = "${config.systemd.package}/bin/systemctl try-restart home-assistant.service";
  };
}
