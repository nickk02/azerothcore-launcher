//! Saved logins in the OS store: Credential Manager on Windows, Keychain on macOS.
//! ChromieCraft and the player's own server each get their own, so one server is
//! never sent the other's password.
use crate::realm::is_chromiecraft;
use keyring::Entry;

const SERVICE: &str = "AzerothCore";
const OWN_SLOT: &str = "login";
const CHROMIECRAFT_SLOT: &str = "login-chromiecraft";

fn slot(realm: &str) -> &'static str {
    if is_chromiecraft(realm) { CHROMIECRAFT_SLOT } else { OWN_SLOT }
}

/// The account name is stored with the password as "account\npassword".
pub fn store(realm: &str, account: &str, password: &str) -> keyring::Result<()> {
    Entry::new(SERVICE, slot(realm))?.set_password(&format!("{account}\n{password}"))
}

pub fn get(realm: &str) -> Option<(String, String)> {
    let blob = Entry::new(SERVICE, slot(realm)).ok()?.get_password().ok()?;
    let (account, password) = blob.split_once('\n')?;
    Some((account.to_string(), password.to_string()))
}

/// Forgets every saved login.
pub fn clear() {
    for slot in [OWN_SLOT, CHROMIECRAFT_SLOT] {
        if let Ok(e) = Entry::new(SERVICE, slot) {
            let _ = e.delete_credential();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_server_has_its_own_slot() {
        assert_eq!(slot("logon.chromiecraft.com"), CHROMIECRAFT_SLOT);
        assert_eq!(slot("127.0.0.1"), OWN_SLOT);
        assert_eq!(slot("wss://play.example.com"), OWN_SLOT);
    }
}
