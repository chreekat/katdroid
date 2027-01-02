# Working on readydroid

PLAN.md is the plan and the record of where it stands. Take the next step
that is not done, and mark it done there once its check has passed: a step
is done when its check passed, not when it builds.

Work goes straight to main, with no pull request to wait for.

Never use Google's SDK or NDK, not even to compare with: see Design in
PLAN.md.

After an edit, check its layer first: `bin/base-check` for `base/`, and
`nix develop .#haskell -c bin/haskell-check` for `haskell/app/`. Each takes
seconds, and needs neither the other layer nor a phone.

Most checks run anywhere Nix does: builds and `nix flake check`. A check on
the phone needs the workstation the phone is plugged into, where
`nix develop -c bin/phone-check` runs the test app and checks its answer.
A cloud session that reaches such a check pushes its commits and the APK
alone (`cachix --host https://readydroid.cachix.org push readydroid "$(nix
build --no-link --print-out-paths .#test-app)"`), and ends by asking for that
run, naming the commit.

Hand any build to the workstation the same way: push it to
readydroid.cachix.org and give its /nix/store path. Anyone can read that
cache, so nothing private goes in it: no keys, personal data, or map data that
isn't ours to share.

The project was called katdroid. That name stays on the test key, as an app on
a phone can only be updated with the key it was installed with, and on the old
cache, as apps pinned to older commits fetch from it.

After changing the toolchain, fill the cache with `bin/cache-push` from the
dev shell.
