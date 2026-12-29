//! AI Gateway de Nuxai (`ai-core`).
//!
//! API local compatible con OpenAI que escucha solo en un socket Unix
//! (ADR 0014 y ADR 0021). Las aplicaciones hablan con el gateway; el gateway
//! habla con los motores a través de la interfaz común [`engine::Engine`].

pub mod admission;
pub mod api;
pub mod auth;
pub mod engine;
pub mod engines;
pub mod guard;
pub mod sanitize;
pub mod server;
