# desktop

Code repos you work on often don't sync well through syncthing: it picks up
half-written files, `.git/index`, lock files and build output while you're still
working.
So the working copy and the synced copy are kept apart:

- `~/desktop/<repo>`: the working tree. It lives only on this machine and is
  never synced. On ceka it is its own userdata subvolume and is also
  `XDG_DESKTOP_DIR`.
- `~/inaba/<year>/<whatever>/<repo>`: a bare repo. It sits in its normal spot
  in inaba, syncthing copies it to the other machines, and each working tree
  uses it as its git remote `inaba`.

Work gets from one machine to another only by committing and pushing to `inaba`.
Changes you haven't committed stay on the machine they were made on.

Anyone can push to the bare repos. Git objects never conflict, but refs can: if
you push the same branch from two machines before syncthing has caught up, you
get `.sync-conflict` files. To avoid that, don't push the same branch from two
places at once, or use a separate branch per machine (e.g. `wip/ceka`).

## Scripts

Paths are given relative to `~/inaba`, and the working tree is always
`~/desktop/<basename>`.

- `move.fish 2026/Aug/etc-nixos`: turns an existing working tree in inaba into
  this layout. It moves the tree to `~/desktop/etc-nixos` (uncommitted,
  untracked and ignored files come along), creates the bare repo
  `~/inaba/2026/Aug/bare-etc-nixos`, and pushes every branch and tag to it as
  `inaba`. The `bare-` prefix is only for moving existing trees over; repos
  made with `new.fish` don't have it.
- `checkout.fish 2026/Aug/etc-nixos`: clones the bare repo into
  `~/desktop/etc-nixos`, with the remote named `inaba`.
- `new.fish 2027/Jan/foo`: for an existing repo `~/desktop/foo`, creates the
  bare repo `~/inaba/2027/Jan/foo`, adds it as `inaba` and pushes everything.
- `status.fish`: fetches `inaba` for every repo in `~/desktop` and lists the
  ones with uncommitted changes, untracked files, or branches that aren't in
  `inaba`.
