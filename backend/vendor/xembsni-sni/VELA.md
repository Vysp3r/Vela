# StatusNotifierItem publisher

From [xembsni](https://github.com/jmylchreest/xembsni), revision
7de94a2afdc8bed78afd448b4dbe49076de3b98a, crates/sni by John Mylchreest.
Upstream declares MIT OR Apache-2.0. The standalone manifest uses the same
dependencies. In PublishedItem::publish, connect before exporting the item so
Id includes the unique connection name. Keep the existing well-known SNI
name, object path, activation methods and human-readable title.
