//! Control de admisión del gateway (ADR 0025, recortado para M1).
//!
//! Delante del motor hay un número fijo de turnos de generación (por defecto
//! uno: un solo motor en CPU, ADR 0019) y una cola acotada por clase de
//! prioridad: `Dictado` > `Chat` > `Indexado`. La clase la fija el gateway
//! según el endpoint, nunca la pide la app.
//!
//! - Si hay turno libre y nadie espera, la petición entra.
//! - Si no, espera en la cola de su clase; si esa cola está llena, se rechaza
//!   y el servidor responde `429` con `Retry-After`.
//! - Al soltar un turno se le pasa a quien espera en la clase de mayor
//!   prioridad (por orden de llegada dentro de la clase).
//! - Quien espera y se va (el cliente se desconecta y se suelta el futuro)
//!   sale de la cola. Si el turno ya le había llegado, vuelve a soltarse.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;

use tokio::sync::oneshot;

/// Clase de prioridad, de mayor a menor.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Class {
    /// STT y TTS interactivos (aún sin endpoint).
    Dictado,
    /// Conversación.
    Chat,
    /// Trabajo de fondo (aún sin endpoint).
    Indexado,
}

impl Class {
    const ALL: [Class; 3] = [Class::Dictado, Class::Chat, Class::Indexado];

    fn index(self) -> usize {
        match self {
            Class::Dictado => 0,
            Class::Chat => 1,
            Class::Indexado => 2,
        }
    }
}

/// Configuración de la admisión.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Limits {
    /// Generaciones a la vez en el motor.
    pub generations: usize,
    /// Profundidad máxima de la cola de cada clase: `[dictado, chat, indexado]`.
    pub queue: [usize; 3],
    /// Lo que se responde en `Retry-After` por cada petición delante.
    /// Provisional hasta medir tokens/s en la VM de 4 GB (ADR 0025).
    pub retry_per_request: Duration,
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            generations: 1,
            queue: [2, 1, 2],
            retry_per_request: Duration::from_secs(10),
        }
    }
}

/// Presupuesto por petición (ADR 0025, punto 4). Se comprueba antes de
/// pedir turno y antes de llegar al motor.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Budget {
    /// Tope de `max_tokens`; también el valor que se manda al motor si la
    /// petición no lo pide, para que ninguna respuesta sea interminable.
    pub max_tokens: u32,
    /// Tope de bytes de entrada (mensajes, documentos y fuentes). Es una cota
    /// gruesa: sin tokenizador en el gateway, el motor sigue rechazando lo
    /// que no cabe en su contexto.
    pub max_input_bytes: usize,
}

impl Budget {
    /// Presupuesto provisional a partir del contexto del motor
    /// (`NUXAI_CONTEXTO`): un cuarto para la respuesta y el resto para la
    /// entrada, a 4 bytes por token. A medir en la VM de 4 GB (#180).
    pub fn for_context(context_tokens: u32) -> Self {
        let max_tokens = (context_tokens / 4).max(1);
        let input_tokens = context_tokens.saturating_sub(max_tokens) as usize;
        Self {
            max_tokens,
            max_input_bytes: input_tokens.saturating_mul(4),
        }
    }
}

impl Default for Budget {
    fn default() -> Self {
        Self::for_context(4096)
    }
}

/// La cola de la clase está llena.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rejected {
    /// Segundos sugeridos para `Retry-After` (al menos 1).
    pub retry_after_secs: u64,
}

struct Waiter {
    id: u64,
    tx: oneshot::Sender<Permit>,
}

struct State {
    active: usize,
    next_id: u64,
    queues: [VecDeque<Waiter>; 3],
}

impl State {
    fn waiting(&self) -> usize {
        self.queues.iter().map(VecDeque::len).sum()
    }

    fn pop_highest(&mut self) -> Option<Waiter> {
        Class::ALL
            .iter()
            .find_map(|c| self.queues[c.index()].pop_front())
    }
}

struct Inner {
    limits: Limits,
    state: Mutex<State>,
}

/// Admisión compartida por todas las peticiones del gateway.
#[derive(Clone)]
pub struct Admission {
    inner: Arc<Inner>,
}

/// Turno de generación. Mientras exista, cuenta como generación activa; al
/// soltarse pasa a quien espera.
pub struct Permit {
    admission: Option<Admission>,
}

impl Drop for Permit {
    fn drop(&mut self) {
        if let Some(adm) = self.admission.take() {
            adm.release();
        }
    }
}

/// Quita de la cola a quien deja de esperar.
struct QueueGuard {
    admission: Admission,
    class: Class,
    id: u64,
}

impl Drop for QueueGuard {
    fn drop(&mut self) {
        let mut st = self.admission.lock();
        st.queues[self.class.index()].retain(|w| w.id != self.id);
    }
}

impl Admission {
    pub fn new(limits: Limits) -> Self {
        let limits = Limits {
            generations: limits.generations.max(1),
            ..limits
        };
        Self {
            inner: Arc::new(Inner {
                limits,
                state: Mutex::new(State {
                    active: 0,
                    next_id: 0,
                    queues: [VecDeque::new(), VecDeque::new(), VecDeque::new()],
                }),
            }),
        }
    }

    pub fn limits(&self) -> &Limits {
        &self.inner.limits
    }

    fn lock(&self) -> MutexGuard<'_, State> {
        // Un pánico con el candado tomado no deja el estado a medias: cada
        // sección crítica solo hace operaciones que no fallan.
        self.inner
            .state
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    /// Generaciones activas y peticiones en cola (para pruebas y `/health`).
    pub fn snapshot(&self) -> (usize, usize) {
        let st = self.lock();
        (st.active, st.waiting())
    }

    /// Pide un turno. Devuelve `Err` en seguida si la cola de la clase está
    /// llena; si no, espera su turno. Soltar el futuro abandona la cola.
    pub async fn acquire(&self, class: Class) -> Result<Permit, Rejected> {
        let (rx, guard) = {
            let mut st = self.lock();
            if st.active < self.inner.limits.generations && st.waiting() == 0 {
                st.active += 1;
                return Ok(Permit {
                    admission: Some(self.clone()),
                });
            }
            let queue = &st.queues[class.index()];
            if queue.len() >= self.inner.limits.queue[class.index()] {
                let ahead = st.active + st.waiting();
                let per = self.inner.limits.retry_per_request.as_secs().max(1);
                return Err(Rejected {
                    retry_after_secs: per.saturating_mul(ahead.max(1) as u64),
                });
            }
            let id = st.next_id;
            st.next_id += 1;
            let (tx, rx) = oneshot::channel();
            st.queues[class.index()].push_back(Waiter { id, tx });
            (
                rx,
                QueueGuard {
                    admission: self.clone(),
                    class,
                    id,
                },
            )
        };
        let result = rx.await;
        drop(guard);
        // El emisor solo se suelta sin enviar si la admisión desaparece.
        result.map_err(|_| Rejected {
            retry_after_secs: self.inner.limits.retry_per_request.as_secs().max(1),
        })
    }

    /// Suelta un turno: se lo pasa a quien espera con más prioridad o, si no
    /// hay nadie, baja las generaciones activas.
    fn release(&self) {
        loop {
            let waiter = {
                let mut st = self.lock();
                match st.pop_highest() {
                    Some(w) => w,
                    None => {
                        st.active = st.active.saturating_sub(1);
                        return;
                    }
                }
            };
            // El turno pasa sin soltar `active`. Si quien esperaba ya se fue,
            // el permiso vuelve sin soltarse y se prueba con el siguiente.
            let permit = Permit {
                admission: Some(self.clone()),
            };
            match waiter.tx.send(permit) {
                Ok(()) => return,
                Err(mut returned) => {
                    returned.admission = None;
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;
    use tokio::time::timeout;

    const SHORT: Duration = Duration::from_millis(200);

    fn limits(queue: [usize; 3]) -> Limits {
        Limits {
            generations: 1,
            queue,
            retry_per_request: Duration::from_secs(10),
        }
    }

    #[tokio::test]
    async fn one_generation_then_queue_then_reject() -> Result<(), Rejected> {
        let adm = Admission::new(limits([0, 1, 0]));
        let first = adm.acquire(Class::Chat).await?;
        assert_eq!(adm.snapshot(), (1, 0));

        let queued = {
            let adm = adm.clone();
            tokio::spawn(async move { adm.acquire(Class::Chat).await })
        };
        tokio::time::sleep(Duration::from_millis(20)).await;
        assert_eq!(adm.snapshot(), (1, 1));

        let third = adm.acquire(Class::Chat).await;
        assert_eq!(third.err().map(|r| r.retry_after_secs), Some(20));

        drop(first);
        let second = timeout(SHORT, queued).await;
        assert!(matches!(second, Ok(Ok(Ok(_)))), "el de la cola no entró");
        Ok(())
    }

    #[tokio::test]
    async fn higher_class_goes_first() -> Result<(), Rejected> {
        let adm = Admission::new(limits([1, 1, 1]));
        let first = adm.acquire(Class::Chat).await?;
        let (tx, mut order) = tokio::sync::mpsc::unbounded_channel();
        for class in [Class::Indexado, Class::Chat, Class::Dictado] {
            let adm = adm.clone();
            let tx = tx.clone();
            tokio::spawn(async move {
                if let Ok(p) = adm.acquire(class).await {
                    let _ = tx.send(class);
                    tokio::time::sleep(Duration::from_millis(5)).await;
                    drop(p);
                }
            });
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        drop(first);
        let mut got = Vec::new();
        for _ in 0..3 {
            if let Ok(Some(c)) = timeout(SHORT, order.recv()).await {
                got.push(c);
            }
        }
        assert_eq!(got, vec![Class::Dictado, Class::Chat, Class::Indexado]);
        Ok(())
    }

    #[tokio::test]
    async fn leaving_the_queue_frees_the_slot() -> Result<(), Rejected> {
        let adm = Admission::new(limits([0, 1, 0]));
        let first = adm.acquire(Class::Chat).await?;
        let waiting = {
            let adm = adm.clone();
            tokio::spawn(async move { adm.acquire(Class::Chat).await })
        };
        tokio::time::sleep(Duration::from_millis(20)).await;
        assert_eq!(adm.snapshot(), (1, 1));
        waiting.abort();
        let _ = waiting.await;
        assert_eq!(adm.snapshot(), (1, 0));

        // Ahora cabe otro en la cola y entra al soltar el primero.
        let next = {
            let adm = adm.clone();
            tokio::spawn(async move { adm.acquire(Class::Chat).await })
        };
        tokio::time::sleep(Duration::from_millis(20)).await;
        drop(first);
        assert!(matches!(timeout(SHORT, next).await, Ok(Ok(Ok(_)))));
        Ok(())
    }

    #[tokio::test]
    async fn releasing_with_nobody_waiting_frees_the_generation() -> Result<(), Rejected> {
        let adm = Admission::new(limits([0, 0, 0]));
        let p = adm.acquire(Class::Chat).await?;
        assert!(adm.acquire(Class::Chat).await.is_err());
        drop(p);
        assert_eq!(adm.snapshot(), (0, 0));
        let again = adm.acquire(Class::Chat).await?;
        assert_eq!(adm.snapshot(), (1, 0));
        drop(again);
        Ok(())
    }
}
