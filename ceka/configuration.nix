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

let
  whisperModel = "whisper-large-v3-turbo-int8-ov";
  sherpaModel = "sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-560ms-int8-2026-06-11";

  dictate = pkgs.writers.writePython3Bin "dictate" {
    libraries = p: [
      p.openvino-genai
      p.numpy
    ];
    makeWrapperArgs = [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath [
        pkgs.pipewire
        pkgs.libnotify
        pkgs.wl-clipboard
      ])
    ];
    doCheck = false;
  } ./dictate.py;

  dictate-stream = pkgs.writers.writePython3Bin "dictate-stream" {
    libraries = p: [
      p.sherpa-onnx
      p.numpy
    ];
    makeWrapperArgs = [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath [
        pkgs.pipewire
        pkgs.wl-clipboard
      ])
    ];
    doCheck = false;
  } ./dictate-stream.py;

  flick = pkgs.writers.writePython3Bin "flick" {
    libraries = p: [ p.evdev ];
    makeWrapperArgs = [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath [
        pkgs.fcitx5
        pkgs.libnotify
      ])
    ];
    doCheck = false;
  } ./flick.py;

in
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
    ../evolution.nix
  ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  systemd.package = pkgs.systemd.overrideAttrs (old: {
    patches = old.patches ++ [
      (pkgs.fetchpatch {
        url = "https://github.com/systemd/systemd/commit/9103e2c887237aa2b87e35258b4e1ff9564331c9.patch";
        hash = "sha256-zLaruigeIpU1Z5PsuZhVomxRqyAS3dyuPBgsaDmu7aQ=";
      })
    ];
  });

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
  boot.loader.timeout = 0; # press space at POST and hold to select boot entry
  boot.kernelParams = [
    "systemd.machine_id=74c0a26c197628be7f2ad4906aeba03a"
    "quiet"
  ];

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
    settings.publish = {
      disable-publishing = false;
      publish-addresses = true;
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
    (
      (python3.withPackages (p: [
        p.openvino-genai
        p.huggingface-hub
      ]))
      // {
        # Sphinx resolves CPython's search scorer relative to the working directory.
        doc = python3.doc.overrideAttrs {
          preBuildSphinx = "cd Doc";
          sphinxRoot = ".";
          # The hook already installs HTML under share/doc/${name}.
          postInstallSphinx = "";
        };
      }
    )
    (writers.writePython3Bin "beancount-classify" {
      libraries = p: [
        p.openvino-genai
        p.beancount
      ];
      doCheck = false;
    } ./beancount-classify.py)
    dictate
    dictate-stream
    flick
  ];

  systemd.user.services.dictate-model-whisper = {
    description = "Download the Whisper model for dictate";
    wantedBy = [ "default.target" ];
    unitConfig.ConditionPathExists = "!%h/.var/models/${whisperModel}";
    unitConfig.ConditionUser = "kiyurica";
    serviceConfig = {
      Type = "oneshot";
      ExecStartPre = "${pkgs.networkmanager}/bin/nm-online -q -t 3600";
      ExecStart = [
        "${pkgs.python3Packages.huggingface-hub}/bin/hf download OpenVINO/${whisperModel} --local-dir %h/.var/models/.${whisperModel}.part"
        "${pkgs.coreutils}/bin/mv -T %h/.var/models/.${whisperModel}.part %h/.var/models/${whisperModel}"
      ];
      Restart = "on-failure";
      RestartSec = "1min";
    };
  };

  systemd.user.services.dictate-model-sherpa = {
    description = "Download the streaming ASR model for dictate-stream";
    wantedBy = [ "default.target" ];
    path = [ pkgs.bzip2 ];
    unitConfig.ConditionPathExists = "!%h/.var/models/${sherpaModel}";
    unitConfig.ConditionUser = "kiyurica";
    serviceConfig = {
      Type = "oneshot";
      ExecStartPre = "${pkgs.networkmanager}/bin/nm-online -q -t 3600";
      ExecStart = [
        "${pkgs.coreutils}/bin/mkdir -p %h/.var/models/.${sherpaModel}.part"
        "${pkgs.curl}/bin/curl -fL --retry 5 -C - -o %h/.var/models/.${sherpaModel}.part/${sherpaModel}.tar.bz2 https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/${sherpaModel}.tar.bz2"
        "${pkgs.gnutar}/bin/tar -xjf %h/.var/models/.${sherpaModel}.part/${sherpaModel}.tar.bz2 -C %h/.var/models/.${sherpaModel}.part"
        "${pkgs.coreutils}/bin/mv -T %h/.var/models/.${sherpaModel}.part/${sherpaModel} %h/.var/models/${sherpaModel}"
        "${pkgs.coreutils}/bin/rm -r %h/.var/models/.${sherpaModel}.part"
      ];
      Restart = "on-failure";
      RestartSec = "1min";
    };
  };

  hjem.users.kiyurica.rum.desktops.niri.config = ''
    include "${pkgs.writeText "dictate.kdl" ''
      binds {
          Mod+V { spawn-sh "systemctl --user kill -s INT dictate || systemd-run --user --collect --unit=dictate ${dictate}/bin/dictate"; }
      }
    ''}"
  '';

  hardware.cpu.intel.npu.enable = true;

  users.users.kiyurica.extraGroups = [
    "kvm"
    "input"
    "uinput"
  ];

  hardware.uinput.enable = true;

  assr.power-logger.enable = true;

  kiyurica.evolution-canvas-gradescope = {
    enable = true;
    gradescopeSemester = "Fall";
    credFile = ./evolution-canvas-gradescope-env.cred;
  };

  assr.ssh-agent = {
    enable = true;
    keyDir = "/home/kiyurica/.var/ssh";
  };

  programs.ssh.extraConfig = ''
    Match localuser kiyurica
      UserKnownHostsFile ~/.var/ssh/known_hosts
  '';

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

  hjem.users.kiyurica.xdg.config.files."user-dirs.dirs".text = ''
    XDG_DESKTOP_DIR="$HOME/desktop"
  '';

  # yt-dlp cannot autodetect the Firefox profile here
  hjem.users.kiyurica.xdg.config.files."yt-dlp/config".text =
    "--cookies-from-browser firefox:~/.var/nixpak-app/org.mozilla.firefox/config/mozilla/firefox";

  hjem.users.kiyurica.xdg.config.files."fontconfig/fonts.conf".text = ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <selectfont>
        <rejectfont>
          <pattern><patelt name="family"><string>Noto Sans CJK KR</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Sans CJK SC</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Sans CJK TC</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Sans CJK HK</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Serif CJK KR</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Serif CJK SC</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Serif CJK TC</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Serif CJK HK</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Sans Mono CJK KR</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Sans Mono CJK SC</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Sans Mono CJK TC</string></patelt></pattern>
          <pattern><patelt name="family"><string>Noto Sans Mono CJK HK</string></patelt></pattern>
        </rejectfont>
      </selectfont>
      <alias binding="same">
        <family>sans-serif</family>
        <prefer><family>Atkinson Hyperlegible Next</family></prefer>
      </alias>
    </fontconfig>
  '';

  systemd.services."hjem-activate@".environment.RUST_BACKTRACE = "1";
  hjem.linkerOptions = [ "--verbose" ];

  services.syncthing.settings.folders."geofront".path = lib.mkForce "/home/kiyurica/GF-01";

  assr.eduroam = {
    enable = true;
    client-cert-cred = ../secrets/eduroam-client-cert-ceka.cred;
    private-key-password-cred = ../secrets/eduroam-private-key-password-ceka.cred;
  };
}
