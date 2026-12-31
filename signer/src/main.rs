//! `kalzit-catalog-signer`, the only program that sees the catalog key.
//!
//! ```text
//! kalzit-catalog-signer <site directory> <keys/catalog.pub> <signature directory>
//! ```
//!
//! Signs the exact bytes of the site's `catalog.json` in Kalzit's catalog context
//! (Kalzit-dev/Kalzit plugin-api/src/signing.rs, `CATALOG_CONTEXT`), and those of `store.json`,
//! which the Kalzit website shows, in a context of its own, so neither signature counts for the
//! other file. It uses the key in the environment variable `KALZIT_CATALOG_SIGNING_KEY` (32 bytes
//! in base64, as `kalzit-sign keygen` writes them), and writes `catalog.json.sig` and
//! `store.json.sig`: `{ "keyId", "signature" }`. The key must belong to the public key committed in
//! the registry, so a wrong secret fails here; the signature is checked before it is written. The
//! key is never printed.

use std::path::Path;
use std::process::ExitCode;

use base64::Engine as _;
use base64::engine::general_purpose::STANDARD as BASE64;
use ed25519_dalek::{Signer as _, SigningKey, VerifyingKey};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

/// The context line of a catalog index signature; must equal Kalzit's `CATALOG_CONTEXT`.
const CATALOG_CONTEXT: &[u8] = b"kalzit-plugin-catalog-v1\n";

/// The context line of the store data's signature; the registry tool and the website know it too.
const STORE_CONTEXT: &[u8] = b"kalzit-plugin-store-v1\n";

const KEY_ENV: &str = "KALZIT_CATALOG_SIGNING_KEY";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(text) => {
            println!("{text}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}

/// The key id Kalzit computes: the first 8 bytes of the public key's SHA-256, in hex.
fn key_id(key: &VerifyingKey) -> String {
    Sha256::digest(key.as_bytes())[..8].iter().map(|b| format!("{b:02x}")).collect()
}

fn run(args: &[String]) -> Result<String, String> {
    let [site, public_path, out] = args else {
        return Err("usage: kalzit-catalog-signer <site directory> <keys/catalog.pub> <signature directory>".into());
    };
    let public_text = std::fs::read_to_string(public_path).map_err(|e| format!("{public_path}: {e}"))?;
    let public_bytes: [u8; 32] = BASE64
        .decode(public_text.trim())
        .ok()
        .and_then(|b| b.try_into().ok())
        .ok_or_else(|| format!("{public_path}: not a base64 Ed25519 public key"))?;
    let expected = VerifyingKey::from_bytes(&public_bytes).map_err(|e| format!("{public_path}: {e}"))?;

    let secret = Zeroizing::new(std::env::var(KEY_ENV).map_err(|_| format!("{KEY_ENV} is not set"))?);
    let seed = Zeroizing::new(BASE64.decode(secret.trim()).map_err(|_| format!("{KEY_ENV} is not base64"))?);
    let seed: Zeroizing<[u8; 32]> =
        Zeroizing::new(seed.as_slice().try_into().map_err(|_| format!("{KEY_ENV} is not 32 bytes"))?);
    let key = SigningKey::from_bytes(&seed);
    if key.verifying_key() != expected {
        return Err(format!(
            "{KEY_ENV} belongs to key {}, but {public_path} is key {}",
            key_id(&key.verifying_key()),
            key_id(&expected)
        ));
    }

    // Both files are read and signed before anything is written.
    let mut signed = Vec::new();
    for (name, context) in [("catalog.json", CATALOG_CONTEXT), ("store.json", STORE_CONTEXT)] {
        let path = Path::new(site).join(name);
        let content = std::fs::read(&path).map_err(|e| format!("{}: {e}", path.display()))?;
        signed.push((name, signature_file(&key, context, &content)?));
    }
    for (name, file) in signed {
        let path = Path::new(out).join(format!("{name}.sig"));
        std::fs::write(&path, file).map_err(|e| format!("{}: {e}", path.display()))?;
    }
    Ok(format!("signed catalog.json and store.json with key {}", key_id(&expected)))
}

/// The signature file over `content` in `context`, checked before it is returned.
fn signature_file(key: &SigningKey, context: &[u8], content: &[u8]) -> Result<String, String> {
    let message = [context, content].concat();
    let signature = key.sign(&message);
    let public = key.verifying_key();
    public.verify_strict(&message, &signature).map_err(|e| format!("the new signature does not verify: {e}"))?;
    let (id, text) = (key_id(&public), BASE64.encode(signature.to_bytes()));
    Ok(format!("{{\"keyId\":\"{id}\",\"signature\":\"{text}\"}}\n"))
}
