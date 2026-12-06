{
  lib,
  pkgs,
  nixpak,
  ...
}:

let
  mkNixPak = nixpak.lib.nixpak {
    inherit (pkgs) lib;
    inherit pkgs;
  };

  nextEvent =
    pkgs.runCommand "evolution-next-event"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
      }
      ''
        makeWrapper ${pkgs.python3.withPackages (ps: [ ps.pygobject3 ])}/bin/python3 \
          $out/bin/evolution-next-event \
          --add-flags ${../../hjem/evolution_next_event.py} \
          --set GI_TYPELIB_PATH ${
            lib.makeSearchPath "lib/girepository-1.0" [
              pkgs.evolution-data-server
              pkgs.glib.out
              pkgs.gobject-introspection
              pkgs.json-glib
              pkgs.libical
              pkgs.libsoup_3
            ]
          }
      '';

  sandboxed = mkNixPak {
    config = {
      app.package = nextEvent;
      app.binPath = "bin/evolution-next-event";

      dbus.policies = {
        "org.gnome.evolution.dataserver.Sources5" = "talk";
        "org.gnome.evolution.dataserver.Calendar8" = "talk";
      };

      # datetime.astimezone() reads /etc/localtime; without it every time renders as UTC.
      timeZone.enable = true;

      bubblewrap.dieWithParent = true;
    };
  };
in
{
  _module.args.nextEventSandbox = sandboxed.config.env;

  environment.systemPackages = [ sandboxed.config.env ];
}
