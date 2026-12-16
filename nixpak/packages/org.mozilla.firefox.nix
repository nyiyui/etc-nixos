# https://github.com/A1ca7raz/nurpkgs/blob/0636255a9b67e86618a29737c2dc0304fbb5326e/pkgs/_nixpaks/_modules/desktop.nix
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

  sandboxed = mkNixPak {
    config =
      { sloth, ... }:
      {
        imports = [
          ../modules/xdg-home.nix
          (import ../modules/flatpak.nix { appId = "org.mozilla.firefox"; })
          ../modules/gui-base.nix
          ../modules/network.nix
        ];
        app.package = pkgs.firefox;

        dbus.policies = {
          "org.mpris.MediaPlayer2.firefox.*" = "own";
          "org.freedesktop.NetworkManager" = "talk";
        };

        fonts.fonts = config.fonts.packages; # https://github.com/nixpak/nixpak/issues/196

        bubblewrap = {
          dieWithParent = true;
          bind.ro = [
            [
              "${pkgs.firefox}/lib/firefox"
              "/app/etc/firefox"
            ]
            # needed for enumerating security keys (libudev hidraw scan)
            "/sys"
            "/run/udev"
          ];
          bind.dev = [
            "/dev/shm"
          ]
          ++ map (i: "/dev/hidraw${toString i}") (lib.range 0 15)
          # needed for USB webcams (uvcvideo)
          ++ map (i: "/dev/video${toString i}") (lib.range 0 15);
        };
      };
  };
in
{
  environment.systemPackages = [ sandboxed.config.env ];

  xdg.mime.defaultApplications = {
    "x-scheme-handler/http" = "firefox.desktop";
    "x-scheme-handler/https" = "firefox.desktop";
    "text/html" = "firefox.desktop";
    "application/xhtml+xml" = "firefox.desktop";
  };
}
