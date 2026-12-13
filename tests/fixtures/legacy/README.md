# Python-era compatibility fixtures

These files were produced by the former Python installer and desktop/setup
commands using a disposable home and synthetic data. The fixtures contain no
files from a real desktop. Keep the synthetic archived byte streams and content-addressed
checkpoint files intact. The checkout path in the two archive manifests was
replaced with a synthetic path before publication.

- `private.zip` exercises private-archive path relocation, wallpaper assets,
  shared defaults and executable modes.
- `checkpoint/` contains the original Python JSON and blob for a checkpoint of
  one synthetic executable. Its manifest hash is the saved revision.
- `desktop-recovery/` contains an applied Python desktop recovery journal, its
  saved original blob and the bytes that were applied.
- `setup-recovery/` contains an applied Python setup transaction. The fixture
  replaces its disposable absolute config prefix before replaying it with Rust.
- `installation/` contains a Python checkout-install journal and both backed-up
  paths. The broken unit symlink is represented by its target string so the
  package source manifest can remain free of symlinks.
