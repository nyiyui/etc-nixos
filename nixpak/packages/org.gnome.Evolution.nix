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
        app.package = evolution;
        app.binPath = "bin/evolution";
        app.extraEntrypoints = factories;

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
          bind.dev = [ "/dev/shm" ];
          bind.ro = [ "/etc/dconf" ];
        };
      };
  };
in
{
  _module.args.evolutionSandbox = sandboxed.config.env;

  environment.systemPackages = [ (lib.hiPrio sandboxed.config.env) ];
}
