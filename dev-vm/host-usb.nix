{ config, pkgs, ... }:
let
  usbip = config.boot.kernelPackages.usbip;
  gateway = "10.100.0.1";

  # Assignments live on tmpfs: usbip-host's match_busid table is in-memory
  # driver state, so it is empty after every boot. Keeping our record in /run
  # makes the two expire together instead of leaving a stale file that claims
  # a port is exported when the kernel no longer thinks so.
  assignDir = "/run/dev-vm-usb";

  resolveWorkspace = ''
    WORKSPACE=''${WORKSPACE:-$PWD}
    WORKSPACE=$(realpath "$WORKSPACE")
    CANDIDATE="$WORKSPACE"
    while :; do
      if [ -d "/var/lib/dev-vm/$(printf '%s' "$CANDIDATE" | sha256sum | cut -c1-12)" ]; then
        WORKSPACE="$CANDIDATE"
        break
      fi
      [ "$CANDIDATE" = "/" ] && break
      CANDIDATE=$(dirname "$CANDIDATE")
    done
    HASH=$(printf '%s' "$WORKSPACE" | sha256sum | cut -c1-12)
    VM_DIR="/var/lib/dev-vm/$HASH"
    if [ ! -d "$VM_DIR" ]; then
      echo "no dev-vm for $WORKSPACE (run dev-vm-enter there first)" >&2
      exit 1
    fi
    PORTFILE="${assignDir}/$HASH"
  '';

  # "1-4.*" means every downstream port of the hub at 1-4, occupied or not, so
  # that anything plugged in later is claimed on arrival.
  expandPorts = ''
    PORTS=()
    for ARG in "$@"; do
      case "$ARG" in
        *.\*)
          HUB=''${ARG%.\*}
          MAXCHILD="/sys/bus/usb/devices/$HUB/maxchild"
          if [ ! -r "$MAXCHILD" ]; then
            echo "$HUB is not a hub (no $MAXCHILD)" >&2
            exit 1
          fi
          N=$(cat "$MAXCHILD")
          for i in $(seq 1 "$N"); do PORTS+=("$HUB.$i"); done
          ;;
        *)
          PORTS+=("$ARG")
          ;;
      esac
    done
  '';

  parseArgs = ''
    WORKSPACE=""
    ARGS=()
    while [ $# -gt 0 ]; do
      case "$1" in
        -w | --workspace)
          WORKSPACE="$2"
          shift 2
          ;;
        *)
          ARGS+=("$1")
          shift
          ;;
      esac
    done
    if [ ''${#ARGS[@]} -eq 0 ]; then
      echo "usage: $0 [-w WORKSPACE] BUSID... | HUBID.'*'" >&2
      exit 1
    fi
  '';

  assignScript = pkgs.writeShellApplication {
    name = "dev-vm-assign-usb";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      systemd
      usbip
    ];
    text = ''
      ${parseArgs}
      ${resolveWorkspace}
      set -- "''${ARGS[@]}"
      ${expandPorts}

      mkdir -p ${assignDir}
      touch "$PORTFILE"
      for BUSID in "''${PORTS[@]}"; do
        grep -qxF "$BUSID" "$PORTFILE" || echo "$BUSID" >> "$PORTFILE"
        # match_busid is consulted on every device arrival, so a device that
        # re-enumerates on this port (an MCU resetting, a Flipper entering DFU)
        # is reclaimed by usbip-host without re-binding.
        if [ ! -e "/sys/bus/usb/devices/$BUSID" ]; then
          echo "add $BUSID" > /sys/bus/usb/drivers/usbip-host/match_busid
          echo "$BUSID: registered (no device present)"
        elif [ "$(basename "$(readlink -f "/sys/bus/usb/devices/$BUSID/driver")")" = usbip-host ]; then
          echo "$BUSID: already exported"
        else
          usbip bind -b "$BUSID"
        fi
        # Same unit the udev rule triggers, so both paths behave identically
        # and land in one journal.
        systemctl start "dev-vm-usb-attach@$BUSID.service" || true
      done
    '';
  };

  unassignScript = pkgs.writeShellApplication {
    name = "dev-vm-unassign-usb";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      usbip
    ];
    text = ''
      ${parseArgs}
      ${resolveWorkspace}
      set -- "''${ARGS[@]}"
      ${expandPorts}

      # No guest-side detach: unbinding here closes the stub's socket and the
      # guest's vhci_hcd tears the port down itself (vhci_shutdown_connection
      # -> vhci_device_reset). usbip unbind also drops the busid from
      # match_busid and rebinds the normal driver; the explicit del covers
      # ports registered while empty, where unbind has no device to act on.
      for BUSID in "''${PORTS[@]}"; do
        usbip unbind -b "$BUSID" 2>/dev/null \
          || echo "del $BUSID" > /sys/bus/usb/drivers/usbip-host/match_busid \
          || true
        if [ -f "$PORTFILE" ]; then
          grep -vxF "$BUSID" "$PORTFILE" > "$PORTFILE.new" || true
          mv "$PORTFILE.new" "$PORTFILE"
        fi
      done
    '';
  };

  listScript = pkgs.writeShellApplication {
    name = "dev-vm-list-usb";
    runtimeInputs = with pkgs; [
      coreutils
      gnused
      usbutils
    ];
    text = ''
      echo "# host USB topology"
      lsusb -t
      echo
      echo "# dev-vm assignments (cleared on reboot; re-assign after boot)"
      shopt -s nullglob
      for PORTFILE in ${assignDir}/*; do
        [ -s "$PORTFILE" ] || continue
        VM_DIR="/var/lib/dev-vm/$(basename "$PORTFILE")"
        NAME=$(cat "$VM_DIR/hostname" 2>/dev/null || basename "$PORTFILE")
        WS=$(cat "$VM_DIR/workspace-path" 2>/dev/null || echo "?")
        echo "$NAME ($WS)"
        sed 's/^/  /' "$PORTFILE"
      done
    '';
  };
  usbBusids = pkgs.writers.writeFish "dev-vm-usb-busids" (builtins.readFile ./usb-busids.fish);

  usbAssigned = pkgs.writers.writeFish "dev-vm-usb-assigned" (builtins.readFile ./usb-assigned.fish);

  assignCompletion = pkgs.writeTextDir "share/fish/vendor_completions.d/dev-vm-assign-usb.fish" ''
    complete -c dev-vm-assign-usb -f
    complete -c dev-vm-assign-usb -s w -l workspace -x -a '(__fish_complete_directories)'
    complete -c dev-vm-assign-usb -a '(${usbBusids})'
  '';

  unassignCompletion = pkgs.writeTextDir "share/fish/vendor_completions.d/dev-vm-unassign-usb.fish" ''
    complete -c dev-vm-unassign-usb -f
    complete -c dev-vm-unassign-usb -s w -l workspace -x -a '(__fish_complete_directories)'
    complete -c dev-vm-unassign-usb -a '(${usbAssigned})'
  '';
in
{
  environment.systemPackages = [
    usbip
    assignScript
    assignCompletion
    unassignScript
    unassignCompletion
    listScript
  ];

  boot.kernelModules = [ "usbip_host" ];

  # usbipd has no bind-address option; the vm0-only firewall rule below is what
  # keeps it off every other interface.
  systemd.services.usbipd = {
    description = "USB/IP device daemon for dev-vms";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${usbip}/bin/usbipd";
      Restart = "on-failure";
    };
  };

  networking.firewall.interfaces.vm0.allowedTCPPorts = [ 3240 ];

  # Every usb_device arrival is offered to the attach unit, which ignores
  # busids no dev-vm has claimed. Matching DRIVER=="usbip-host" instead would
  # miss exactly the case that matters: a device that re-enumerated comes back
  # on the generic usb driver, because stub_probe declines it even though its
  # match_busid entry survived.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", TAG+="systemd", ENV{SYSTEMD_WANTS}+="dev-vm-usb-attach@$kernel.service"
  '';

  systemd.services."dev-vm-usb-attach@" = {
    description = "Attach USB device %i to its assigned dev-vm";
    path = with pkgs; [
      coreutils
      gnugrep
      openssh
      usbip
    ];
    serviceConfig = {
      Type = "oneshot";
    };
    scriptArgs = "%i";
    script = ''
      BUSID="$1"
      shopt -s nullglob
      for PORTFILE in ${assignDir}/*; do
        grep -qxF "$BUSID" "$PORTFILE" || continue
        if [ "$(basename "$(readlink -f "/sys/bus/usb/devices/$BUSID/driver")")" != usbip-host ]; then
          usbip bind -b "$BUSID"
        fi
        VM_DIR="/var/lib/dev-vm/$(basename "$PORTFILE")"
        IP=$(cat "$VM_DIR/ip" 2>/dev/null) || continue
        [ -n "$IP" ] || continue
        echo "attaching $BUSID to $(cat "$VM_DIR/hostname") at $IP"
        ssh -i "$VM_DIR/id_ed25519" \
          -o StrictHostKeyChecking=no \
          -o UserKnownHostsFile=/dev/null \
          -o ConnectTimeout=5 \
          -o BatchMode=yes \
          "kiyurica@$IP" \
          "run0 usbip attach -r ${gateway} -b $BUSID"
      done
    '';
  };
}
