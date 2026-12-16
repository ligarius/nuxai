# ADR 0030: Llave de firma en software hasta tener un token (excepción al ADR 0017)

- Estado: propuesto
- Fecha: 2026-12-16
- Issue: #63
- Ajusta: [ADR 0017](0017-firma-sbom-y-reproducibilidad.md) (dónde vive la llave), de forma temporal

## Contexto

El [ADR 0017](0017-firma-sbom-y-reproducibilidad.md) pide firmar las releases con una llave OpenPGP en un token de hardware. Ese token no existe y comprarlo tiene un costo que Liga no quiere asumir ahora. Sin llave no hay primera release, que es el primer entregable de la ruta demo (M1.1 de la ruta demo, #176). Liga tampoco tiene soportes extraíbles para guardar la llave fuera de línea.

## Decisión

1. **Excepción temporal:** hasta tener un token, la llave de firma vive en software, en el `~/.gnupg` del computador de Liga, protegida por una frase de paso larga que solo Liga conoce. Misma estructura que el ADR 0017: primaria solo de certificación, subllave ed25519 de firma con caducidad de 2 años.
2. **Respaldo:** la llave privada exportada en armor (`gpg --armor --export-secret-keys`) y el certificado de revocación se guardan como notas seguras en el gestor de contraseñas de Liga. El archivo exportado se borra del disco después de copiarlo.
3. **Nunca en el CI ni fuera del equipo de Liga:** igual que en el ADR 0017; `firmar.sh` sigue negándose a correr en el CI. Nadie más, tampoco Claude, recibe la llave privada ni la frase.
4. **Se declara:** las notas de cada release firmada bajo esta excepción dicen que la llave está en software.
5. **Fin de la excepción:** cuando haya un token, se crea en él una subllave de firma nueva desde la primaria, se revoca la subllave en software y se publica la llave pública actualizada (procedimiento en [custodia-llave.md](../security/custodia-llave.md)). Antes de la beta pública se revisa si la primaria, que estuvo en un equipo conectado, también se cambia.

## Estado de la llave creada (2026-12-16)

- Primaria ed25519 solo de certificación, sin caducidad: `41D393221D67BFBE202438B2D261D00C0660A4AE`.
- Subllave ed25519 de firma, vence el 2028-12-15: `02E44024F4732F617FA7AA659156FCB19A76BF74`.
- Las dos llaves privadas están en el mismo computador (Windows, GnuPG 2.4.5 de Git for Windows), cifradas con la frase de paso. La llave **no** se creó con el equipo desconectado de la red: es una diferencia más con el ADR 0017 y refuerza el punto 5 (revisar la primaria antes de la beta pública).

## Consecuencias

- Buenas: la primera release firmada no depende de una compra; la verificación para quien descarga es idéntica (`verificar.sh`, `SHA256SUMS.gpg`).
- Malas: un malware en el computador de Liga que capture la frase de paso puede firmar como Nuxai; con token no podría extraer la llave. El certificado de revocación queda en el mismo gestor que la llave: si el gestor se pierde, se pierden los dos.
- Seguridad: riesgo aceptado por escrito en el [modelo de amenazas](../security/threat-model.md) mientras dure la excepción.

## Alternativas consideradas

- **Esperar al token:** cumple el ADR 0017, pero bloquea M1 sin fecha.
- **Firma sin llave (Sigstore) en el CI:** descartada en el ADR 0017; sigue sin encajar con lo que espera quien verifica una ISO de Linux.
- **Llave en un secreto de GitHub Actions:** una cuenta o una acción comprometida la expone; peor que el equipo de Liga.
