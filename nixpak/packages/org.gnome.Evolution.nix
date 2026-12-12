{
  config,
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

  evolution = pkgs.evolutionWithPlugins.override {
    plugins = [
      pkgs.evolution
      pkgs.evolution-ews
    ];
  };

  mailExpiry = config.hardware.cpu.intel.npu.enable;

  typelibs = lib.makeSearchPath "lib/girepository-1.0" [
    pkgs.evolution-data-server
    pkgs.glib.out
    pkgs.gobject-introspection
    pkgs.json-glib
    pkgs.libical
    pkgs.libsoup_3
  ];

  mailExpiryJob =
    pkgs.runCommand "mail-expiry"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
      }
      ''
        makeWrapper ${
          pkgs.python3.withPackages (p: [
            p.openvino-genai
            p.pygobject3
          ])
        }/bin/python3 $out/libexec/mail-expiry \
          --add-flags ${../../hjem/mail_expiry.py} \
          --set EDS_EXTRA_PREFIXES ${pkgs.evolution-ews} \
          --prefix GIO_EXTRA_MODULES : ${pkgs.glib-networking}/lib/gio/modules \
          --set GI_TYPELIB_PATH ${typelibs}
        makeWrapper ${pkgs.python3.withPackages (p: [ p.pygobject3 ])}/bin/python3 $out/bin/mail-expiry-check \
          --add-flags "${../../hjem/mail_expiry.py} check" \
          --set EDS_EXTRA_PREFIXES ${pkgs.evolution-ews} \
          --prefix GIO_EXTRA_MODULES : ${pkgs.glib-networking}/lib/gio/modules \
          --set GI_TYPELIB_PATH ${typelibs}
      '';

  factories = [
    "/libexec/evolution-source-registry"
    "/libexec/evolution-calendar-factory"
    "/libexec/evolution-addressbook-factory"
    "/libexec/evolution-user-prompter"
  ];

  sandboxed = mkNixPak {
    config =
      { sloth, ... }:
      {
        imports = [
          ../modules/xdg-home.nix
          (import ../modules/flatpak.nix { appId = "org.gnome.Evolution"; })
          ../modules/gui-base.nix
          ../modules/network.nix
        ];
        app.package =
          if mailExpiry then
            pkgs.symlinkJoin {
              inherit (evolution) name;
              paths = [
                evolution
                mailExpiryJob
              ];
            }
          else
            evolution;
        app.binPath = "bin/evolution";
        app.extraEntrypoints =
          factories
          ++ lib.optionals mailExpiry [
            "/libexec/mail-expiry"
            "/bin/mail-expiry-check"
          ];

        dbus.policies = {
          "org.gnome.evolution.dataserver.Sources5" = "own";
          "org.gnome.evolution.dataserver.Calendar8" = "own";
          "org.gnome.evolution.dataserver.AddressBook10" = "own";
          "org.gnome.evolution.dataserver.UserPrompter0" = "own";
          "org.freedesktop.NetworkManager" = "talk";
        };

        dbus.args = [ "--log" ];

        pasta.enable = true;

        fonts.fonts = config.fonts.packages; # https://github.com/nixpak/nixpak/issues/196

        bubblewrap = {
          dieWithParent = true;
          bind.dev = [ "/dev/shm" ] ++ lib.optional mailExpiry "/dev/accel";
          bind.ro = [
            "/etc/dconf"
          ]
          ++ lib.optionals mailExpiry [
            "/sys/class/accel"
            (sloth.concat' sloth.homeDir "/.var/models")
          ];
        };
      };
  };
in
{
  _module.args.evolutionSandbox = sandboxed.config.env;

  environment.systemPackages = [
    (lib.hiPrio sandboxed.config.env)
  ]
  ++ lib.optional mailExpiry (pkgs.writers.writeFishBin "mail-expiry-pick" ../../ceka/mail-expiry-pick.fish);

  systemd.user = lib.mkIf mailExpiry {
    services.mail-expiry-classify = {
      unitConfig.ConditionACPower = true;
      serviceConfig.Type = "oneshot";
      serviceConfig.ExecStart = "${sandboxed.config.env}/libexec/mail-expiry classify";
    };
    timers.mail-expiry-classify = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "hourly";
      timerConfig.Persistent = true;
    };
    services.mail-expiry-archive = {
      serviceConfig.Type = "oneshot";
      serviceConfig.ExecStart = "${sandboxed.config.env}/libexec/mail-expiry archive";
    };
    timers.mail-expiry-archive = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "daily";
      timerConfig.Persistent = true;
    };
  };
}
