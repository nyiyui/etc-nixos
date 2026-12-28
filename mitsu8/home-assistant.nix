{ config, ... }:
let
  certDomain = "${config.networking.hostName}.tailcbbed9.ts.net";
in
{
  services.home-assistant = {
    enable = true;
    extraComponents = [
      "default_config"
      "met"
      "analytics"
      "google_translate"
      "radio_browser"
      "shopping_list"
      "isal"
      "switchbot_cloud"
      "bluetooth"
      "switchbot"
    ];
    config = {
      default_config = { };
      "automation ui" = "!include automations.yaml";
      "scene ui" = "!include scenes.yaml";
      "script ui" = "!include scripts.yaml";
      http = {
        ssl_certificate = "/var/lib/hass/tailscale.crt";
        ssl_key = "/var/lib/hass/tailscale.key";
      };
    };
  };

  systemd.tmpfiles.rules = [
    "f /var/lib/hass/automations.yaml 0644 hass hass - -"
    "f /var/lib/hass/scripts.yaml 0644 hass hass - -"
    "f /var/lib/hass/scenes.yaml 0644 hass hass - -"
  ];

  services.tailscale.permitCertUid = "hass";

  systemd.services.hass-tailscale-cert = {
    after = [
      "tailscaled.service"
      "network-online.target"
    ];
    wants = [
      "tailscaled.service"
      "network-online.target"
    ];
    before = [ "home-assistant.service" ];
    unitConfig.StartLimitIntervalSec = 0;
    wantedBy = [ "home-assistant.service" ];
    serviceConfig = {
      Type = "oneshot";
      User = "hass";
      Group = "hass";
      ExecStart = "${config.services.tailscale.package}/bin/tailscale cert --cert-file ${config.services.home-assistant.config.http.ssl_certificate} --key-file ${config.services.home-assistant.config.http.ssl_key} ${certDomain}";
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
    pathConfig.PathChanged = config.services.home-assistant.config.http.ssl_certificate;
  };

  systemd.services.hass-tailscale-cert-changed.serviceConfig = {
    Type = "oneshot";
    ExecStart = "${config.systemd.package}/bin/systemctl try-restart home-assistant.service";
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 8123 ];

  users.users.hass.extraGroups = [ "bluetooth" ];
}
