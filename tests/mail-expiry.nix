{ pkgs, nixpak }:

let
  mkNixPak = nixpak.lib.nixpak {
    inherit (pkgs) lib;
    inherit pkgs;
  };

  sandboxedSecretTool =
    (mkNixPak {
      config =
        { sloth, ... }:
        {
          imports = [
            ../nixpak/modules/xdg-home.nix
            (import ../nixpak/modules/flatpak.nix { appId = "org.gnome.Evolution"; })
          ];
          app.package = pkgs.libsecret;
          app.binPath = "bin/secret-tool";

          dbus.enable = true;
          dbus.policies."org.freedesktop.portal.Desktop" = "talk";

          bubblewrap.bind.ro = [ "/etc/machine-id" ];
        };
    }).config.env;

  fakeModel = pkgs.writeTextDir "openvino_genai.py" ''
    class ChatHistory(list):
        pass

    class _Config:
        max_new_tokens = 0

    class LLMPipeline:
        def __init__(self, *args, **kwargs):
            pass

        def get_generation_config(self):
            return _Config()

        def generate(self, history, config):
            if "Subject: personal" in history[1]["content"]:
                return "<think>no date</think>NONE"
            return "<think>daily digest</think>2026-01-01"
  '';
in

pkgs.testers.runNixOSTest {
  name = "mail-expiry";

  node.specialArgs = { inherit nixpak; };

  nodes.mail =
    { config, ... }:
    {
      users.users.alice = {
        isNormalUser = true;
        password = "hunter2";
      };
      services.dovecot2 = {
        enable = true;
        enablePAM = true;
        settings = {
          dovecot_config_version = config.services.dovecot2.package.version;
          dovecot_storage_version = config.services.dovecot2.package.version;
          protocols = [ "imap" ];
          mail_driver = "maildir";
          mail_path = "%{home}/Maildir";
          auth_allow_cleartext = true;
          ssl = "no";
        };
      };
      networking.firewall.allowedTCPPorts = [ 143 ];
    };

  nodes.machine =
    { nodes, ... }:
    {
      imports = [ ../evolution.nix ];

      hardware.cpu.intel.npu.enable = true;

      users.users.alice = {
        isNormalUser = true;
        uid = 1000;
        linger = true;
      };

      xdg.portal = {
        enable = true;
        extraPortals = [
          pkgs.gnome-keyring
          pkgs.xdg-desktop-portal-gtk
        ];
        config.common = {
          default = "gtk";
          "org.freedesktop.impl.portal.Secret" = "gnome-keyring";
        };
      };

      systemd.user.services.graphical-session-stub = {
        wants = [ "graphical-session.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${pkgs.coreutils}/bin/true";
        };
      };

      networking.defaultGateway = nodes.mail.networking.primaryIPAddress;

      virtualisation = {
        memorySize = 4096;
        cores = 2;
        diskSize = 8192;
      };
    };

  testScript =
    { nodes, ... }:
    let
      mailIP = nodes.mail.networking.primaryIPAddress;
      dovecot = nodes.mail.services.dovecot2.package;
    in
    ''
      start_all()

      mail.wait_for_unit("dovecot.service")
      mail.succeed("doveadm mailbox create -s -u alice Archive")
      for subject in ["digest one", "digest two", "personal note"]:
          mail.succeed(
              f"printf 'From: bob@example.com\\nTo: alice@example.com\\nSubject: {subject}\\n"
              f"Date: Mon, 09 Nov 2026 10:00:00 +0000\\nMessage-ID: <{subject.replace(' ', '.')}@test>\\n\\nbody\\n'"
              " | ${dovecot}/libexec/dovecot/deliver -d alice"
          )
      mail.succeed("doveadm search -u alice mailbox INBOX ALL | wc -l | grep -x 3")

      machine.wait_for_unit("user@1000.service")
      env = "XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
      as_alice = "su alice -c 'export " + env + "; {}'"

      app = "/home/alice/.var/nixpak-app/org.gnome.Evolution"
      machine.succeed(f"su alice -c 'mkdir -p {app}/config/evolution/sources'")
      machine.succeed(
          f"su alice -c 'cat > {app}/config/evolution/sources/test-imap.source' <<'EOF'\n"
          "[Data Source]\n"
          "DisplayName=Test IMAP\n"
          "Enabled=true\n"
          "Parent=\n"
          "\n"
          "[Mail Account]\n"
          "BackendName=imapx\n"
          "ArchiveFolder=folder://test-imap/Archive\n"
          "NeedsInitialSetup=false\n"
          "\n"
          "[Authentication]\n"
          "Host=${mailIP}\n"
          "Port=143\n"
          "User=alice\n"
          "Method=\n"
          "RememberPassword=true\n"
          "\n"
          "[Security]\n"
          "Method=none\n"
          "EOF"
      )

      machine.succeed(
          f"echo | su alice -c '{env} ${pkgs.gnome-keyring}/bin/gnome-keyring-daemon --unlock --components=secrets --daemonize'"
      )
      machine.succeed(as_alice.format("systemctl --user start graphical-session-stub.service"))
      machine.wait_until_succeeds(
          as_alice.format(
              "busctl --user get-property org.freedesktop.portal.Desktop "
              "/org/freedesktop/portal/desktop org.freedesktop.portal.Secret version | grep -q 1"
          )
      )
      machine.succeed(
          as_alice.format(
              "echo -n hunter2 | ${sandboxedSecretTool}/bin/secret-tool store --label=test "
              "xdg:schema org.gnome.Evolution.Data.Source e-source-uid test-imap"
          )
      )

      check = machine.succeed(as_alice.format("mail-expiry-check 2>&1"))
      print(check)
      assert "test-imap (Test IMAP, imapx): logged in, 3 inbox messages" in check, check
      assert "test-imap (Test IMAP, imapx): archive folder Archive" in check, check

      dates = f"{app}/.local/share/mail-expiry/dates.txt"

      machine.succeed(as_alice.format("systemctl --user set-environment PYTHONPATH=${fakeModel}"))
      machine.succeed(as_alice.format("systemctl --user start mail-expiry-classify.service"))
      print(machine.succeed(f"cat {dates}"))
      machine.succeed(f"grep -c '^? 2026-01-01 test-imap ' {dates} | grep -x 2")
      machine.succeed(f"grep -c '^n - test-imap .* personal note$' {dates} | grep -x 1")

      machine.succeed(f"su alice -c \"sed -i 's/^? /y /' {dates}\"")
      machine.succeed(as_alice.format("systemctl --user start mail-expiry-archive.service"))
      print(machine.succeed(f"cat {dates}"))
      machine.succeed(f"grep -c '^a 2026-01-01 test-imap ' {dates} | grep -x 2")

      mail.succeed("doveadm search -u alice mailbox Archive ALL | wc -l | grep -x 2")
      mail.succeed("doveadm search -u alice mailbox INBOX ALL | wc -l | grep -x 1")
      mail.succeed("doveadm fetch -u alice hdr.subject mailbox INBOX ALL | grep -i 'personal note'")
    '';
}
