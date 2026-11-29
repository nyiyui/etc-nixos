# Sets dark mode on when the sun is down
{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.assr.desktop.niri.enable {
    # Allow darkman to access geoclue.
    services.geoclue2.appConfig.darkman = {
      isAllowed = true;
      isSystem = true;
    };

    users.users.kiyurica.packages = [ pkgs.darkman ];

    environment.systemPackages = [ pkgs.gnome-themes-extra ];

    xdg.portal.extraPortals = [ pkgs.darkman ];
    xdg.portal.config.niri."org.freedesktop.impl.portal.Settings" = [
      "darkman" # org.freedesktop.apparance color-scheme only
      "gnome"
    ];

    # Extend retry delay in case GeoClue takes some time to start.
    systemd.user.services.darkman.serviceConfig.RestartSec = 3;

    hjem.users.kiyurica = {
      xdg.config.files."darkman/config.yaml".text = ''
        # Wait for geoclue to supply location data
        usegeoclue: true
      '';

      # GTK3 has no color-scheme setting, so an appropriate theme must be set
      # instead.
      xdg.data.files."darkman/gtk-theme" = {
        executable = true;
        text = ''
          #!${pkgs.runtimeShell}
          set -eu

          case "''${1-}" in
            dark) theme=Adwaita-dark ;;
            light) theme=Adwaita ;;
            *)
              echo "usage: $0 <dark|light>" >&2
              exit 1
              ;;
          esac

          ${pkgs.dconf}/bin/dconf write /org/gnome/desktop/interface/gtk-theme "'$theme'"
        '';
      };
    };
  };
}
