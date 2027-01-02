#!/usr/bin/env fish
# usage: checkout.fish <path under ~/inaba>   e.g. checkout.fish 2026/Aug/etc-nixos

if test (count $argv) -ne 1
    echo "usage: checkout.fish <path under ~/inaba>" >&2
    exit 2
end

git clone -o inaba $HOME/inaba/$argv[1] $HOME/desktop/(basename $argv[1])
