#!/usr/bin/env fish
set dir ~/.var/nixpak-app/org.gnome.Evolution/.local/share/mail-expiry

if not set -q MAIL_EXPIRY_PICK_LOCKED
    exec env MAIL_EXPIRY_PICK_LOCKED=1 flock $dir/lock (status fish-path) (status filename)
end

set help "y - archive after this date
n - never archive
e - edit the date
s - skip, decide later
q - quit, decide the rest later
? - print help"

set result
set quit 0
for line in (cat $dir/dates.txt)
    set fields (string split ' ' -- $line)
    if test $quit = 0; and test "$fields[1]" = "?"
        set day $fields[2]
        while true
            printf '\n'
            printf '%s' $fields[5] | base64 -d
            printf '\n\n'
            read -P "Archive after $day [y,n,e,s,q,?]? " answer; or exit 1
            switch $answer
                case y
                    set line "y $day $fields[3] $fields[4]"
                    break
                case n
                    set line "n - $fields[3] $fields[4]"
                    break
                case e
                    read -P "New date (YYYY-MM-DD): " new; or exit 1
                    if string match -qr '^\d{4}-\d{2}-\d{2}$' -- $new; and date -d $new >/dev/null 2>&1
                        set day $new
                    else
                        echo "not a date: $new"
                    end
                case s ''
                    break
                case q
                    set quit 1
                    break
                case '*'
                    echo $help
            end
        end
    end
    set -a result $line
end

set out (mktemp $dir/dates.XXXXXX)
printf '%s\n' $result >$out
mv $out $dir/dates.txt
