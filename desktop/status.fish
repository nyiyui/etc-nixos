#!/usr/bin/env fish
# usage: status.fish
# Lists ~/desktop repos with uncommitted changes, untracked files, or branches not in inaba.

for tree in $HOME/desktop/*/
    test -d $tree.git; or continue
    set -l name (basename $tree)

    if not git -C $tree remote get-url inaba >/dev/null 2>&1
        echo "$name: no inaba remote"
        continue
    end
    git -C $tree fetch -q inaba

    git -C $tree diff --quiet HEAD 2>/dev/null
    or echo "$name: uncommitted changes"
    git -C $tree ls-files --others --exclude-standard --error-unmatch . >/dev/null 2>&1
    and echo "$name: untracked files"

    for branch in (git -C $tree for-each-ref --format='%(refname:short)' refs/heads)
        git -C $tree merge-base --is-ancestor refs/heads/$branch refs/remotes/inaba/$branch 2>/dev/null
        or echo "$name: $branch not pushed to inaba"
    end
end
