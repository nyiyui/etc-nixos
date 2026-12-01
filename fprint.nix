{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Only enable fingerprint login on stacks that require user attention,
  # notwithstanding stacks that are so commonly used, that the risks are
  # outweighed.
  fingerprintServices = [
    "login"
    "swaylock"
    "systemd-run0"
    "systemd-user"
  ];

  # Skip fingerprint while the lid is closed.
  # https://discourse.nixos.org/t/temporarily-disable-fprintd/38296/2
  isLidOpen = pkgs.writeShellScript "is-lid-open" ''
    set -euo pipefail
    lidstate="$(${config.systemd.package}/bin/busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager LidClosed 2>/dev/null)"
    [ "$lidstate" = "b false" ]
  '';
in
{
  services.fprintd = {
    enable = true;
    enablePam = false; # Only put fprint in certain stacks.
    tod.enable = true;
    tod.driver = pkgs.libfprint-2-tod1-goodix;
  };

  security.pam.services = lib.genAttrs fingerprintServices (name: {
    fprintAuth = true;
    rules.auth.fprintd-only-if-lid-open = {
      enable = config.assr.laptop.fingerprintBlockedByLid;
      order = config.security.pam.services.${name}.rules.auth.fprintd.order - 1;
      control = "[success=ok ignore=ignore default=1]";
      modulePath = "${config.security.pam.package}/lib/security/pam_exec.so";
      args = [
        "quiet"
        "quiet_log"
        "${isLidOpen}"
      ];
    };
  });
}
