{ ... }:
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
    };
  };

  systemd.tmpfiles.rules = [
    "f /var/lib/hass/automations.yaml 0644 hass hass - -"
    "f /var/lib/hass/scripts.yaml 0644 hass hass - -"
    "f /var/lib/hass/scenes.yaml 0644 hass hass - -"
  ];

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 8123 ];

  users.users.hass.extraGroups = [ "bluetooth" ];
}
