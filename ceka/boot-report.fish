#!/usr/bin/env fish

begin
    systemd-analyze
    systemd-analyze critical-chain
    systemd-analyze blame
    systemd-analyze critical-chain --user
    systemd-analyze blame --user
    journalctl -b -o short-monotonic --no-pager
end &>(path change-extension txt (status filename))
