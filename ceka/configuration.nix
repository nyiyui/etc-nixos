{
  config,
  specialArgs,
  lib,
  pkgs,
  assr,
  hjem,
  nextEventSandbox,
  ...
}:

{
  imports = [
    specialArgs.disko.nixosModules.disko
    ./hardware-configuration.nix
    ./disko-config.nix
    ./pin-unlock
    assr.nixosModules.appliance
    ../fprint.nix
    ../syncthing.nix
    ../thunderbolt.nix
    ../common.nix
    ../sound.nix
    ../tpm.nix
    ../niri-hjem
    ../hjem
    ../tarmak.nix
    ../dev-vm/host.nix
    hjem.nixosModules.default
    ../ssh-agent.nix
    ../nixpak/packages/org.keepassxc.KeePassXC.nix
    ../nixpak/packages/org.mozilla.firefox.nix
    ../nixpak/packages/org.mozilla.Thunderbird.nix
    ../nixpak/packages/org.signal.Signal.nix
    ../nixpak/packages/evolution-next-event.nix
    ../gatech-vpn.nix
    ../eduroam.nix
    ../evolution.nix
  ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # temporary workaround - need to fix properly later (!)
  image.repart.mkfsOptions.erofs = [
    "-b"
    "4096"
  ];

  # Ce_ka has no persistent system-level disk. Consequently:
  # - /var is stored in a LUKS partition with the key held by the TPM without a PIN
  # - System files must be stored on ephemeral storage à la assr's ephemeral-sysroot (i.e., an ext4 partition freshly made on each boot).
  # - /etc/machine-id is regenerated on every boot (I couldn't find any problems when I did this, and it's one less persistence to worry about).
  # - User-level persistence is handled by mounting dedicated btrfs subvolumes (on the
  #   "userdata" LUKS volume) directly at their target paths, unlocked with a TPM-backed PIN.
  #   - This PIN is entered into the greeter (at first login), which both
  #     authenticates the user and unlocks the volume.

  # === Early Boot
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.timeout = 5;
  boot.kernelParams = [
    "systemd.machine_id=74c0a26c197628be7f2ad4906aeba03a"
    "systemd.log_level=debug"
    "systemd.log_target=console"
  ];
  boot.consoleLogLevel = 7;
  boot.initrd.systemd.emergencyAccess = true;

  boot.initrd.availableKernelModules = [
    "hid"
    "hid_generic"
    "usbhid"
    "xhci_hcd"
  ];

  boot.initrd.systemd.services.dump-journal = {
    wantedBy = [ "emergency.target" ];
    unitConfig.DefaultDependencies = false;
    serviceConfig.Type = "oneshot";
    script = ''
      mkdir -p /esp
      mount -t vfat /dev/disk/by-partlabel/disk-main-ESP /esp
      journalctl -b --no-pager > /esp/initrd-fail.log
      umount /esp
    '';
  };

  users.users.kiyurica = {
    initialHashedPassword = "$6$06vlZ9HBdM/5kbi.$5AN3KD/nmSzcHZO0iu5tMvS4S1xxggYZJhXt.N789GQsdBDRTkzazGYIHei3d9PLepbKXOqHsgwQw4Ha.RY42.";
    # TODO: TPM-backed password hash, and rotate password
  };

  security.sudo.enable = false;

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  #
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  #
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "26.05"; # Did you read the comment?

  networking.hostName = "ceka";

  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = [
      "/home/kiyurica/inaba"
      "/var"
    ];
  };

  services.openssh.hostKeys = [
    {
      path = "/var/lib/ssh_host_ed25519_key";
      type = "ed25519";
    }
  ];

  assr.desktop.niri = {
    enable = true;
    enableUWSM = true;
  };
  kiyurica.greeter.gtkgreet = {
    enable = true;
  };
  systemd.services.greetd = {
    unitConfig.After = lib.mkForce [ "getty@tty1.service" ]; # don't wait for network.target (NM is slow)
    serviceConfig.Type = lib.mkForce "simple";
  };

  # === Timezones
  services.automatic-timezoned.enable = true;
  services.geoclue2.geoProviderUrl = "https://api.positon.xyz/v1/geolocate?key=56aba903-ae67-4f26-919b-15288b44bda9";
  # automatic-timezoned and its geoclue agent have Before=graphical.target by default, which pulls
  # geoclue → network-online.target → tailscaled → NM-wait-online into the greeter's critical path.
  # Remove the ordering so these services start concurrently with (not before) graphical.target.
  systemd.services.automatic-timezoned = {
    wantedBy = lib.mkForce [ "multi-user.target" ];
    before = lib.mkForce [ ];
  };
  systemd.services.automatic-timezoned-geoclue-agent = {
    wantedBy = lib.mkForce [ "multi-user.target" ];
    before = lib.mkForce [ ];
  };

  # Enable mDNS for LAN hostname resolution
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    publish = {
      enable = true;
      addresses = true;
      workstation = true;
    };
  };

  kiyurica.laptop.enable = true;
  assr.tailscale.enable = true;
  kiyurica.gatech-vpn.enable = true;

  networking.networkmanager.settings.keyfile.path = "/var/lib/NetworkManager/system-connections";
  systemd.tmpfiles.rules = [ "d /var/lib/NetworkManager/system-connections 0700 root root -" ];

  environment.systemPackages = with pkgs; [
    helix
    intel-gpu-tools
    libva-utils # vainfo
    powertop
    usbutils
    yubikey-manager
    yubikey-personalization
    chromium
  ];

  users.users.kiyurica.extraGroups = [ "kvm" ];

  assr.power-logger.enable = true;
  assr.ssh-agent = {
    enable = true;
    keyDir = "/home/kiyurica/.var/ssh";
  };

  services.tlp.settings = {
    DISK_DEVICES = "nvme0n1";
    PLATFORM_PROFILE_ON_BAT = "low-power";
    DEVICES_TO_DISABLE_ON_STARTUP = "bluetooth wwan";
  };

  boot.initrd.systemd.repart.device = "/dev/disk/by-id/nvme-XPG_MARS_970_PLUS_2P512LASA8GX";

  # Expose repart.d for bootstrapping the repart-managed partitions (i.e., root, root-verity, ephemeral-sysroot) on a live system.
  system.build.repart = config.environment.etc."repart.d".source;

  # for gnome-keyring
  systemd.user.tmpfiles.users.kiyurica.rules = [
    "d %h/.var/keyrings 0700 - - -"
    "L+ %h/.local/share/keyrings - - - - %h/.var/keyrings"
  ];

  kiyurica.hjem.enable = true;
  hjem.users.kiyurica.imports = [ ./auto-brightness.nix ];

  hjem.users.kiyurica.kiyurica.nextEventCommand = "${nextEventSandbox}/bin/evolution-next-event";

  # yt-dlp cannot autodetect the Firefox profile here
  hjem.users.kiyurica.xdg.config.files."yt-dlp/config".text =
    "--cookies-from-browser firefox:~/.var/nixpak-app/org.mozilla.firefox/config/mozilla/firefox";

  systemd.services."hjem-activate@".environment.RUST_BACKTRACE = "1";
  hjem.linkerOptions = [ "--verbose" ];

  services.syncthing.settings.folders."geofront".path = lib.mkForce "/home/kiyurica/GF-01";

  assr.eduroam.enable = true;
}
