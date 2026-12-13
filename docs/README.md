# Documentation map

Use the [Vela wiki](https://github.com/Vysp3r/Vela/wiki/Home) for installation,
configuration and current user guides. This directory keeps the contracts and
validation needed to work on a particular source revision.

| Document | Scope |
| --- | --- |
| [Current feature scope](features.md) | Supported behavior and documentation ownership |
| [Architecture](architecture.md) | Composition, state ownership and service language |
| [UI](ui.md) | Navigation, tokens, controls, focus and page contracts |
| [Services](services.md) | Native APIs, workers and runtime dependencies |
| [Backend](backend.md) | Rust modules, JSON protocol, worker ownership and builds |
| [Settings search](search-providers.md) | Destination/control matching and ranking |
| [Testing](testing.md) | Required checks, prerequisites and evidence format |
| [Acceptance](acceptance.md) | Current baseline and outstanding live checks |
| [Performance](performance.md) | CPU, memory and responsiveness budgets |
| [Install from source](install-from-source.md) | Build and install the Arch packages |
| [Packaging](packaging.md) | Dependencies, split packages and publication gates |
| [Setup](setup.md) | Transaction engine, wizard and ownership boundaries |
| [Login](login.md) | SDDM, UWSM, keyring and next-boot migration/recovery |
| [Desktop migration](desktop-migration.md) | Shared defaults, private overrides and checkpoints |
| [XWayland scaling](xwayland-scaling.md) | Private policy and reusable compatibility behavior |
| [Dependency review](dependency-review.md) | Compatibility and redistribution notices |

Keep user documentation in the wiki and implementation contracts beside the source.
The small local comfort guide points existing document-opening integrations to the wiki.
Remove obsolete plans, removal notices and superseded validation; recover them from
Git history when needed. Do not add archive pages or duplicate the wiki in this tree.
