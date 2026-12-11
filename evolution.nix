{
  lib,
  pkgs,
  evolutionSandbox,
  ...
}:
let
  python = pkgs.python3.withPackages (ps: [ ps.pygobject3 ]);

  wrapScript =
    name: script:
    pkgs.runCommand name
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
      }
      ''
        makeWrapper ${python}/bin/python3 $out/bin/${name} \
          --add-flags ${script} \
          --prefix PATH : ${lib.makeBinPath [ pkgs.helix ]} \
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

  # Filesystem confinement is bubblewrap's job here: ProtectHome/ProtectSystem would
  # hide the app dir before bwrap can bind it. RestrictNamespaces is omitted because
  # bwrap needs user and mount namespaces; @mount is added back for pivot_root.
  hardening = {
    UMask = "0077";
    NoNewPrivileges = true;
    MemoryDenyWriteExecute = true;
    LockPersonality = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    ProtectClock = true;
    ProtectKernelModules = true;
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
      "AF_NETLINK"
    ];
    SystemCallArchitectures = "native";
    SystemCallFilter = [ "@system-service @mount" ];
    SystemCallErrorNumber = "EPERM";
  };

  wrapped = name: {
    serviceConfig = hardening // {
      ExecStart = [
        ""
        "${evolutionSandbox}/libexec/${name}"
      ];
    };
  };
in
{
  imports = [ ./nixpak/packages/org.gnome.Evolution.nix ];

  programs.dconf.profiles.user.databases = [
    {
      settings."org/gnome/evolution/mail".prompt-check-if-default-mailer = false;
      locks = [ "/org/gnome/evolution/mail/prompt-check-if-default-mailer" ];
    }
  ];

  environment.systemPackages = [
    (wrapScript "evolution-todos" ./hjem/evolution_todos.py)
    (wrapScript "evolution-send-mail" ./hjem/evolution_send_mail.py)
  ];

  services.gnome.evolution-data-server.enable = true;
  services.gnome.evolution-data-server.plugins = [
    pkgs.evolution
    pkgs.evolution-ews
  ];

  systemd.user.services.evolution-source-registry = wrapped "evolution-source-registry";
  systemd.user.services.evolution-calendar-factory = wrapped "evolution-calendar-factory";
  systemd.user.services.evolution-addressbook-factory = wrapped "evolution-addressbook-factory";
  systemd.user.services.evolution-user-prompter = wrapped "evolution-user-prompter";
}
