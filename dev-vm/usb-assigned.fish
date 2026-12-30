#!/usr/bin/env fish

for portfile in /run/dev-vm-usb/*
    set vm (cat /var/lib/dev-vm/(path basename $portfile)/hostname 2>/dev/null; or path basename $portfile)
    for busid in (cat $portfile)
        printf '%s\t%s\n' $busid $vm
    end
end
