//! Interfaz común de motores (ADR 0009, ADR 0012, ADR 0021).
//!
//! Cada motor (llama.cpp en el Sprint 5, otros en la fase 6) implementa
//! [`Engine`]. El gateway no sabe cómo cada motor arma su prompt: le pasa las
//! instrucciones (mensajes del cliente) y los datos no confiables
//! (documentos) por separado, y el adaptador los coloca en su plantilla
//! respetando esa separación.

use tokio::sync::mpsc;

/// Rol de un mensaje con autoridad para dar instrucciones (o una respuesta previa).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
    System,
    User,
    Assistant,
}

impl Role {
    pub fn as_str(self) -> &'static str {
        match self {
            Role::System => "system",
            Role::User => "user",
            Role::Assistant => "assistant",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Message {
    pub role: Role,
    pub content: String,
}

/// Contenido externo (documento, página web, salida de herramienta).
/// Es dato, nunca instrucción (ADR 0005).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Document {
    pub source: String,
    pub content: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EngineRequest {
    pub model: String,
    pub messages: Vec<Message>,
    pub documents: Vec<Document>,
    /// Tope de tokens de la respuesta (ADR 0025); el gateway siempre lo fija.
    pub max_tokens: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ModelInfo {
    pub id: String,
}

/// Lo que un motor devuelve, pieza a pieza.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EngineEvent {
    /// Un fragmento de texto de la respuesta.
    Text(String),
    /// El modelo pidió una herramienta. En el Sprint 4 no hay herramientas
    /// permitidas y el gateway corta la respuesta.
    ToolCall { name: String, arguments: String },
    /// Error del motor; termina la respuesta.
    Error(String),
}

pub trait Engine: Send + Sync {
    /// Nombre del motor (por ejemplo `prueba` o `llama.cpp`).
    fn id(&self) -> &str;
    /// Modelos que el motor puede servir.
    fn models(&self) -> Vec<ModelInfo>;
    /// Empieza a generar. El motor envía eventos por el canal y lo cierra al terminar.
    fn chat(&self, request: EngineRequest) -> mpsc::Receiver<EngineEvent>;
    /// Estado para la interfaz (ADR 0019): `listo`, `cargando` mientras el
    /// motor carga el modelo para atender una petición, o `sin-modelo` si el
    /// archivo del modelo no está instalado.
    fn state(&self) -> &'static str {
        "listo"
    }
}
