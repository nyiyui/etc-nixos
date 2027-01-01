{ pkgs, ... }:
{
  # Forward notification markers from each guest's /vm-meta directory.
  systemd.user.services.dev-vm-notify = {
    description = "Forward dev-VM Claude Code and Codex notifications to desktop";
    wantedBy = [ "default.target" ];
    path = with pkgs; [
      inotify-tools
      jq
      notify-desktop
    ];
    serviceConfig = {
      Restart = "always";
      RestartSec = "2s";
      ExecStart = pkgs.writeShellScript "dev-vm-notify-watch" ''
        inotifywait -m -r -e close_write,moved_to /var/lib/dev-vm \
          --format '%w%f' \
          --include '.*/notify(-codex\.[[:alnum:]]{8})?$' 2>/dev/null |
        while IFS= read -r path; do
          body="Waiting for input"
          case "$path" in
            */notify-codex.*)
              agent=Codex
              [[ -f "$path" && ! -L "$path" ]] || continue
              body+=$'\n'$(head -c 4096 "$path" | jq -Rr @html)
              ;;
            */notify) agent=Claude ;;
            *) continue ;;
          esac
          dir=$(dirname "$path")
          name=$(cat "$dir/hostname" 2>/dev/null | tr -d '[:space:]')
          rm -f "$path"
          notify-desktop --urgency=normal "$agent ($name)" "$body"
        done
      '';
    };
  };
}
