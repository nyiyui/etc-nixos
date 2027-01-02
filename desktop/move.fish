#!/usr/bin/env fish
# usage: move.fish <path under ~/inaba>   e.g. move.fish 2026/Aug/etc-nixos

if test (count $argv) -ne 1
    echo "usage: move.fish <path under ~/inaba>" >&2
    exit 2
end

set -l src $HOME/inaba/$argv[1]
set -l bare $HOME/inaba/(dirname $argv[1])/bare-(basename $argv[1])
set -l tree $HOME/desktop/(basename $argv[1])

if not test -d $src/.git
    echo "$src is not a git working tree" >&2
    exit 1
end
if test -e $bare
    echo "$bare already exists" >&2
    exit 1
end
if test -e $tree
    echo "$tree already exists" >&2
    exit 1
end

mv $src $tree
or exit 1
git init -q --bare $bare
or exit 1
git -C $bare symbolic-ref HEAD (git -C $tree symbolic-ref HEAD)
or exit 1
git -C $tree remote add inaba $bare
or exit 1
git -C $tree push -q -u inaba --all
or exit 1
git -C $tree push -q inaba --tags
