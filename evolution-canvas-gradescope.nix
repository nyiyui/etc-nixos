{
  config,
  pkgs,
  lib,
  caldav-canvas-gradescope,
  ...
}:
let
  cfg = config.kiyurica.evolution-canvas-gradescope;

  gradescopeapi = pkgs.python3Packages.buildPythonPackage {
    pname = "gradescopeapi";
    version = "1.8.1";
    pyproject = true;
    src = caldav-canvas-gradescope.inputs.gradescope-api;
    build-system = [ pkgs.python3Packages.hatchling ];
    dependencies = with pkgs.python3Packages; [
      beautifulsoup4
      fastapi
      pytest
      python-dateutil
      python-dotenv
      requests-toolbelt
      requests
      tzdata
    ];
  };

  python = pkgs.python3.withPackages (p: [
    gradescopeapi
    p.caldav
    p.icalendar
    p.pygobject3
    p.requests
  ]);

  sync =
    pkgs.runCommand "evolution-canvas-gradescope"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
      }
      ''
        makeWrapper ${python}/bin/python3 $out/bin/evolution-canvas-gradescope \
          --add-flags ${./evolution_canvas_gradescope.py} \
          --suffix PYTHONPATH : ${caldav-canvas-gradescope} \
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
in
{
  options.kiyurica.evolution-canvas-gradescope = {
    enable = lib.mkEnableOption "sync Canvas/Gradescope assignments to an Evolution task list";
    gradescopeSemester = lib.mkOption {
      type = lib.types.str;
      example = "Spring";
      description = "Gradescope semester to sync courses from, as shown on the Gradescope home page";
    };
    credFile = lib.mkOption {
      type = lib.types.path;
      description = "shell script exporting EVOLUTION_TASK_LIST, GRADESCOPE_EMAIL, GRADESCOPE_PASSWORD, CANVAS_BASE_URL and CANVAS_COOKIE_HEADER, encrypted with `systemd-creds --user encrypt --name=evolution-canvas-gradescope-env`";
    };
  };
  config = lib.mkIf cfg.enable {
    systemd.user.services.evolution-canvas-gradescope = {
      description = "sync Canvas/Gradescope assignments to an Evolution task list";
      script = ''
        set -eu
        source "$CREDENTIALS_DIRECTORY/evolution-canvas-gradescope-env"
        exec ${sync}/bin/evolution-canvas-gradescope
      '';
      environment.GRADESCOPE_SEMESTER = cfg.gradescopeSemester;
      serviceConfig = {
        Type = "oneshot";
        LoadCredentialEncrypted = [ "evolution-canvas-gradescope-env:${cfg.credFile}" ];
        LockPersonality = true;
        NoNewPrivileges = true;
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
        RestrictRealtime = true;
        SystemCallArchitectures = "native";
      };
    };
    systemd.user.timers.evolution-canvas-gradescope = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = lib.mkDefault "daily";
      timerConfig.Persistent = true;
    };
  };
}
