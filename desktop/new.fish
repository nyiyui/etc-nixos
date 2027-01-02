#!/usr/bin/env fish
# usage: new.fish <path under ~/inaba>   e.g. new.fish 2027/Jan/foo
# ~/desktop/foo must already be a git repo.

if test (count $argv) -ne 1
    echo "usage: new.fish <path under ~/inaba>" >&2
    exit 2
end

set -l bare $HOME/inaba/$argv[1]
set -l tree $HOME/desktop/(basename $argv[1])

if not test -d $tree/.git
    echo "$tree is not a git working tree" >&2
    exit 1
end
if test -e $bare
    echo "$bare already exists" >&2
    exit 1
end

mkdir -p (dirname $bare)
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
