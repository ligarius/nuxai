//! Token local (ADR 0021).
//!
//! El gateway genera un token aleatorio al arrancar y lo deja en un archivo
//! que solo puede leer el grupo de clientes. Cada petición lo trae en
//! `Authorization: Bearer <token>`. El socket ya está protegido por sus
//! permisos; el token añade una segunda barrera y permite revocar todo
//! reiniciando el servicio.

use std::fs::{self, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::Path;

/// Bytes aleatorios del token (256 bits).
const TOKEN_BYTES: usize = 32;

/// Genera un token nuevo con el generador del núcleo (`/dev/urandom`).
pub fn generate_token() -> io::Result<String> {
    let mut bytes = [0u8; TOKEN_BYTES];
    fs::File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

/// Escribe el token con permisos 0640 (dueño lee y escribe, grupo lee).
/// Reemplaza el archivo anterior para que un token viejo no sobreviva.
pub fn write_token_file(path: &Path, token: &str) -> io::Result<()> {
    let tmp = path.with_extension("tmp");
    let _ = fs::remove_file(&tmp);
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o640)
        .open(&tmp)?;
    file.write_all(token.as_bytes())?;
    file.sync_all()?;
    // El umask podría haber quitado bits; se fija explícitamente.
    fs::set_permissions(&tmp, fs::Permissions::from_mode(0o640))?;
    fs::rename(&tmp, path)
}

/// Compara el encabezado `Authorization` con el token sin cortocircuito,
/// para no filtrar por tiempos cuántos caracteres coinciden.
pub fn check_bearer(header: Option<&str>, token: &str) -> bool {
    let Some(value) = header else { return false };
    let Some(given) = value.strip_prefix("Bearer ") else {
        return false;
    };
    constant_time_eq(given.as_bytes(), token.as_bytes())
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (x, y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tokens_are_random_hex_of_64_chars() -> io::Result<()> {
        let a = generate_token()?;
        let b = generate_token()?;
        assert_eq!(a.len(), 64);
        assert!(a.chars().all(|c| c.is_ascii_hexdigit()));
        assert_ne!(a, b);
        Ok(())
    }

    #[test]
    fn bearer_check() {
        assert!(check_bearer(Some("Bearer abc"), "abc"));
        assert!(!check_bearer(Some("Bearer abd"), "abc"));
        assert!(!check_bearer(Some("Bearer ab"), "abc"));
        assert!(!check_bearer(Some("abc"), "abc"));
        assert!(!check_bearer(None, "abc"));
    }

    #[test]
    fn token_file_is_0640_and_replaced() -> io::Result<()> {
        let dir = std::env::temp_dir().join(format!("nuxai-auth-{}", std::process::id()));
        fs::create_dir_all(&dir)?;
        let path = dir.join("token");
        write_token_file(&path, "uno")?;
        write_token_file(&path, "dos")?;
        assert_eq!(fs::read_to_string(&path)?, "dos");
        let mode = fs::metadata(&path)?.permissions().mode() & 0o777;
        assert_eq!(mode, 0o640);
        fs::remove_dir_all(&dir)
    }
}
