# Dependency and redistribution review

Vela uses **GPL-3.0-or-later**, matching ProtonPlus's AppStream declaration.
The root GPL text, crate metadata and package declaration agree. The reviewed
scope is Vela's source/package payload and its locked Rust dependency graph,
with the declared Arch/CachyOS shared-library dependencies.

## Rust dependencies

The [dependency inventory](../backend/DEPENDENCIES.md) covers the backend and tooling
lockfiles, including target-specific crates. Every resolved third-party crate declares
a license. Select MIT where the upstream expression offers it. Other locked crates
declare Apache-2.0 (including its LLVM exception), 0BSD, BSD-3-Clause or Zlib. `unicode-ident` additionally
declares Unicode-3.0. Legacy `MIT/Apache-2.0` expressions
are upstream dual-license declarations. Vela's modified xembsni tray host retains
its upstream MIT OR Apache-2.0 declaration and author attribution.

This compatibility conclusion follows the [GNU compatibility guide](https://www.gnu.org/licenses/quick-guide-gplv3.html)
and [Apache's GPLv3 compatibility statement](https://apache.org/licenses/GPL-compatibility.html).
It applies to the reviewed locked versions, not arbitrary future dependency updates.

## Native dependencies and assets

The release binaries dynamically link the distribution's GLib and GIO,
PulseAudio libraries (LGPL-2.1-or-later) and ordinary compiler/C runtime libraries.
Native Quickshell integration also uses PipeWire (MIT). Shared libraries are not
copied into the Vela payload.
The optional email notifier links system OpenSSL and uses the platform CA store.

Quickshell 0.3.1 is LGPL-3.0-only. The used Qt 6 modules offer LGPLv3/GPLv3 options
compatible with Vela's GPLv3 use; no commercial Qt option is selected. See
[Qt licensing](https://doc.qt.io/qt-6/licensing.html). This package does not bundle proprietary multimedia plugins.
Distribution package licenses/notices continue to apply to separately installed
programs and plugins.

Bundled SVG provenance, exact original hashes and attribution are in
[icons/PROVENANCE.json](../icons/PROVENANCE.json) and
[asset attribution](../icons/ATTRIBUTION.md). Uncertain artwork was replaced;
Adwaita LGPL and Octicons MIT notices are included. No wallpapers, fonts, recordings
or personal assets are bundled.

Refresh this inventory when changing locked dependencies, native linkage or bundled assets.
