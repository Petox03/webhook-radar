# ADR 0001 — Alcance y no-goals del spike webhook-radar

Fecha: 2026-12-03
Estado: aceptado

## Contexto

Queremos aprender Laravel for Rust construyendo algo que no sea otro CRUD. La oportunidad no es demostrar simplemente que Rust puede responder rápido, sino explorar capacidades donde el modelo async/in-process de Rust aporta algo diferente: concurrencia estructurada, bounded pipelines, streaming, cancelación, backpressure y memoria acotada.

También queremos que el resultado sea visual y explicable: una pieza que pueda observarse en tiempo real mediante SSE e Inertia, y que tenga una narrativa de negocio plausible como componente que una app Laravel PHP podría delegar en una arquitectura híbrida.

## Decisión

Construiremos `webhook-radar` como un spike autocontenido de ingestión de webhooks firmados con:

- verificación HMAC;
- validación estricta de schema y tipos de evento;
- pipeline bounded en memoria;
- política explícita de backpressure;
- fan-out SSE;
- métricas y dashboard Inertia en vivo.

El spike se implementará inicialmente dentro de la carpeta/proyecto actual `lararust`, aunque el nombre conceptual y futuro del repositorio sea `webhook-radar`.

## No-goals de v0

- No integración con una aplicación Laravel PHP real.
- No persistencia de eventos en base de datos.
- No autenticación completa de usuarios.
- No multi-tenancy.
- No despliegue multi-nodo.
- No coordinación distribuida de límites o estado.
- No anti-replay completo con timestamp/nonce.
- No benchmark oficial PHP vs Rust.
- No comparativa contra Go.
- No dashboard visualmente complejo ni librerías de gráficas.
- No sistema productivo de webhooks.

## Consecuencias

### Positivas

- El alcance queda lo bastante pequeño para poder terminarlo.
- El proyecto se centra en comportamiento concurrente observable, no en CRUD.
- Las decisiones de backpressure y memoria se vuelven parte explícita del diseño.
- La pieza puede evolucionar después hacia una arquitectura híbrida PHP/Rust si el experimento resulta útil.

### Negativas / riesgos

- v0 no será un sistema seguro o completo para producción.
- Al no tener anti-replay, la firma HMAC v0 solo demuestra autenticidad del payload, no protección contra reenvío.
- Al no persistir eventos, un reinicio pierde historial y métricas.
- Al ser in-memory, el diseño no escala horizontalmente por sí mismo.

## Criterio de revisión

Este ADR deberá revisarse si el spike evoluciona hacia alguna de estas direcciones:

- integración real con Laravel PHP;
- persistencia/auditoría;
- despliegue en más de una réplica;
- uso como servicio real frente a terceros.
