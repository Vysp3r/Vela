# Asset attribution

The symbolic icons identified as Adwaita in [PROVENANCE.json](PROVENANCE.json)
are from **GNOME Project**, [Adwaita Icon Theme 50.0](https://gitlab.gnome.org/GNOME/adwaita-icon-theme/-/tree/50.0).
The utilities and clipboard icons (`applications-utilities-symbolic.svg` and
`edit-paste-symbolic.svg`) come from Adwaita 51.0,
as recorded in their manifest entries. The capture, recording, refresh and save
icons also come from Adwaita 51.0. Vela selects the **LGPL-3.0-only** option offered by upstream. The upstream notice
and license are included in [ADWAITA-COPYING.txt](ADWAITA-COPYING.txt) and
[ADWAITA-LGPL-3.txt](ADWAITA-LGPL-3.txt); the accompanying GPL text is [LICENSE.md](../LICENSE.md).

These SVGs were recopied from the matching distribution package, preserving
geometry and recoloring foregrounds for the shell's dark and light backgrounds.
The manifest records each original path and SHA256. Notifications uses
the upstream preferences-system-notifications icon under a Vela filename. Its
root fill is explicit in each theme variant so unstyled paths do not default to black.
The light variants carry the same attribution and license as their base icons.

The GitHub mark is from [GitHub Octicons](https://github.com/primer/octicons)
under the [MIT license](GITHUB-OCTICONS-LICENSE.txt). The recolored light variant
has the same license. This identifies a link to GitHub, not an endorsement.

The application fallback and website icons are original geometric artwork created
for Vela on 2026-10-04, under GPL-3.0-or-later. They replace assets whose original
provenance was not established. Other previously unmatched icons were replaced
with the known Adwaita sources recorded in the manifest.

No fonts, photographs, wallpapers or audio recordings are bundled in this checkout.
System-selected assets and private wallpapers remain external.
The mail-unread-symbolic envelope and its light variant are original Vela artwork (GPL-3.0-or-later).
The development, graphics and office category symbols and their light variants
are original Vela artwork (GPL-3.0-or-later).
