#!/usr/bin/env fish

set assigned
for portfile in /run/dev-vm-usb/*
    set -a assigned (cat $portfile)
end

for dev in /sys/bus/usb/devices/*-*
    set busid (path basename $dev)
    string match -q '*:*' $busid; and continue

    set name (cat $dev/manufacturer $dev/product 2>/dev/null | string join ' ')
    test -n "$name"; or set name (cat $dev/idVendor $dev/idProduct | string join :)

    contains -- $busid $assigned; or printf '%s\t%s\n' $busid $name

    if test (cat $dev/maxchild) -gt 0
        printf '%s\t%s\n' "$busid.*" "all ports of $name"
    end
end
