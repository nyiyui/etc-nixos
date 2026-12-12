#!/usr/bin/env fish
set dir ~/.var/nixpak-app/org.gnome.Evolution/.local/share/mail-expiry

if not set -q MAIL_EXPIRY_PICK_LOCKED
    exec env MAIL_EXPIRY_PICK_LOCKED=1 flock $dir/lock (status fish-path) (status filename)
end

set help "y - archive after this date
YYYY-MM-DD - archive after that date instead
n - never archive
s - skip, decide later
q - quit, decide the rest later
? - print help"

function save --inherit-variable dir
    set out (mktemp $dir/dates.XXXXXX)
    printf '%s\n' $argv >$out
    mv $out $dir/dates.txt
end

set lines (cat $dir/dates.txt)
set seen
set shown 0
for i in (seq (count $lines))
    set fields (string split -m4 ' ' -- $lines[$i])
    if set -q fields[4]; and not string match -q '#*' -- $lines[$i]
        if contains -- "$fields[3] $fields[4]" $seen
            set lines[$i] ''
            continue
        end
        set -a seen "$fields[3] $fields[4]"
    end
    test "$fields[1]" = "?"; or continue
    set preview (printf '%s' $fields[5] | base64 -d 2>/dev/null | string collect)
    if not string match -q 'From: *' -- $preview
        set preview "Subject: $fields[5]"
    end
    if test $shown = 1
        string repeat -n 80 =
    end
    set shown 1
    while true
        printf '\n%s\n\n' $preview
        read -P "Archive after $fields[2] [y,n,s,q,?,date]? " answer; or exit 1
        switch $answer
            case y
                set lines[$i] "y $fields[2] $fields[3] $fields[4]"
                break
            case n
                set lines[$i] "n - $fields[3] $fields[4]"
                break
            case s ''
                break
            case q
                save (string match -v -- '' $lines)
                exit
            case '*'
                if string match -qr '^\d{4}-\d{2}-\d{2}$' -- $answer; and date -d $answer >/dev/null 2>&1
                    set lines[$i] "y $answer $fields[3] $fields[4]"
                    break
                end
                echo $help
        end
    end
    save (string match -v -- '' $lines)
end
save (string match -v -- '' $lines)
