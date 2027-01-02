# Walk up from $WORKSPACE to the nearest ancestor that already has a VM
# (running or not), so a subdirectory reuses the project's VM.
CANDIDATE="$WORKSPACE"
while :; do
  if [ -d "/var/lib/dev-vm/$(printf '%s' "$CANDIDATE" | sha256sum | cut -c1-12)" ]; then
    if [ "$CANDIDATE" != "$WORKSPACE" ]; then
      echo "Using existing VM for $CANDIDATE (ancestor of $WORKSPACE)." >&2
    fi
    WORKSPACE="$CANDIDATE"
    break
  fi
  case "$CANDIDATE" in
    /home/kiyurica/inaba/*/*/*) ;;
    /home/kiyurica/inaba|/home/kiyurica/inaba/*|/) break ;;
  esac
  CANDIDATE=$(dirname "$CANDIDATE")
done
