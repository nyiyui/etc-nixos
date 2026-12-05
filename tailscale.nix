{ config, lib, ... }:
{
  options.kiyurica.tailscale.enable = lib.mkEnableOption "tailscale";

  config = lib.mkIf config.kiyurica.tailscale.enable {
    services.tailscale = {
      enable = true;
      port = 0;
      authKeyFile = config.age.secrets.tailscale-key.path;
    };
    age.secrets.tailscale-key = {
      file = ./secrets/tailscale-key-${config.networking.hostName}.age;
      mode = "400";
    };
    # Tie tailscaled to network-online.target (not multi-user.target).
    systemd.services.tailscaled = {
      wantedBy = lib.mkForce [ "network-online.target" ];
      before = lib.mkForce [ "network-online.target" ];
      # Trade-off: no remote support logs.
      environment.TS_NO_LOGS_NO_SUPPORT = "true";
      serviceConfig = {
        Nice = 5;
        CPUWeight = 20; # no CPUQuota: DERP-relayed traffic runs through this process
      };
    };
    systemd.services.tailscaled-autoconnect.wantedBy = lib.mkForce [ "tailscaled.service" ];
    # TODO: remove once 72c5bfd80ef45f7a6596bb677cd884785a5fabb2 is in?
    # Defaults to multi-user.target. We may not always be connected to the
    # Internet and therefore the tailnet and so boot should not wait on such
    # a connection.
  };
}
