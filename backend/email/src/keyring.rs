//! The account ID alone never authorizes sending a saved password to a new host.
use super::{Account, Result};
use secret_service::{EncryptionType, SecretService};
use std::collections::HashMap;
const KEY: &str = "keyring";

fn attributes(a: &Account) -> HashMap<&str, &str> {
    HashMap::from([
        ("application", "vela-email-notifier"),
        ("account", a.id.as_str()),
    ])
}
fn unpack(a: &Account, bytes: &[u8]) -> Result<String> {
    let (host, port, tls, user, password): (String, u16, bool, String, String) =
        serde_json::from_slice(bytes).map_err(|_| KEY)?;
    if (host.as_str(), port, tls, user.as_str())
        != (a.host.as_str(), a.port, a.start_tls, a.username.as_str())
    {
        return Err("password");
    }
    Ok(password)
}
async fn service() -> Result<SecretService<'static>> {
    SecretService::connect(EncryptionType::Dh)
        .await
        .map_err(|_| KEY)
}
pub async fn load(a: &Account) -> Result<String> {
    let ss = service().await?;
    let found = ss.search_items(attributes(a)).await.map_err(|_| KEY)?;
    if !found.locked.is_empty() {
        return Err(KEY);
    }
    let item = found.unlocked.first().ok_or("password")?;
    unpack(a, &item.get_secret().await.map_err(|_| KEY)?)
}
pub async fn save(a: &Account, password: &str) -> Result<()> {
    let ss = service().await?;
    let collection = ss.get_default_collection().await.map_err(|_| KEY)?;
    collection.ensure_unlocked().await.map_err(|_| KEY)?;
    let bytes = serde_json::to_vec(&(&a.host, a.port, a.start_tls, &a.username, password))
        .map_err(|_| KEY)?;
    collection
        .create_item(
            "Vela email",
            attributes(a),
            &bytes,
            true,
            "application/json",
        )
        .await
        .map_err(|_| KEY)?;
    Ok(())
}
pub async fn remove(a: &Account) -> Result<()> {
    let ss = service().await?;
    let found = ss.search_items(attributes(a)).await.map_err(|_| KEY)?;
    if !found.locked.is_empty() {
        return Err(KEY);
    }
    for item in found.unlocked {
        item.delete().await.map_err(|_| KEY)?;
    }
    Ok(())
}
