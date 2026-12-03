# Brief v0 — webhook-radar

Fecha: 2026-12-03
Estado: aprobado como dirección inicial del spike

## 1. Naturaleza del proyecto

`webhook-radar` es un spike autocontenido de aprendizaje sobre Laravel for Rust.

Es una pieza de ingestión de webhooks firmados que valida tráfico en caliente, lo introduce en un pipeline concurrente acotado, aplica una política explícita de backpressure y expone métricas/eventos en tiempo real mediante SSE e Inertia.

La narrativa de negocio es una capa ligera que podría situarse delante de una aplicación Laravel PHP para absorber, validar y observar tráfico de webhooks de alto volumen. Aun así, la primera versión será autocontenida y no integrará PHP.

## 2. Lo que no es

- No es un CRUD.
- No es una reescritura completa de una aplicación.
- No es una comparativa oficial PHP vs Rust.
- No es un sistema productivo de webhooks.
- No es una demo de “Rust es rápido porque sí”.
- No es multi-nodo ni distribuido.
- No es durable ante reinicios del proceso.

## 3. Lo que debe demostrar

1. Validación estricta en caliente:
   - firma HMAC;
   - parseo tipado;
   - enums cerrados de eventos;
   - rechazo explícito por causa.

2. Concurrencia in-process:
   - pipeline en memoria;
   - bounded queues/channels;
   - procesamiento concurrente;
   - fan-out a clientes SSE.

3. Backpressure observable:
   - el sistema no acepta trabajo infinito;
   - las colas tienen capacidad máxima;
   - los consumidores lentos no bloquean a los rápidos;
   - el lag/drop se mide y se muestra.

4. Memoria acotada:
   - no acumular eventos ilimitadamente;
   - historial pequeño tipo ring buffer;
   - limpieza de suscriptores desconectados.

5. Observabilidad visual:
   - dashboard Inertia con métricas en vivo;
   - SSE mostrando actividad en tiempo real.

## 4. Tesis central

Laravel Rust puede actuar como una pieza de data-plane para tráfico webhook intenso: validando, clasificando y distribuyendo eventos con concurrencia estructurada, memoria acotada y backpressure visible.

La demo no se considerará exitosa por “ir rápido”, sino por responder bien a estas preguntas:

- ¿Qué ocurre cuando llegan ráfagas?
- ¿Qué ocurre cuando llega tráfico malformado o mal firmado?
- ¿Qué ocurre cuando el pipeline se llena?
- ¿Qué ocurre cuando un consumidor SSE es lento?
- ¿La memoria permanece acotada?
- ¿Podemos ver el comportamiento en vivo?

## 5. Endpoint de ingestión

```text
POST /api/webhooks/ingest
```

Headers iniciales:

```text
X-Webhook-Signature: <hex hmac sha256>
Content-Type: application/json
```

Para v0, la firma será:

```text
HMAC_SHA256(secret, raw_body)
```

La firma se calcula sobre los bytes exactos del body. No se valida sobre un JSON re-serializado. Primero se leen los bytes crudos, luego se verifica HMAC y después se parsea/valida.

## 6. Formato inicial del evento

Envelope JSON estricto:

```json
{
  "id": "evt_01J...",
  "type": "payment_succeeded",
  "occurred_at": "2026-12-03T12:00:00Z",
  "data": {
    "payment_id": "pay_123",
    "amount": "19.99",
    "currency": "USD"
  }
}
```

Tipos iniciales soportados:

- `payment_succeeded`
- `shipment_updated`
- `ping`

Ejemplos de `data`:

### `payment_succeeded`

```json
{
  "payment_id": "pay_123",
  "amount": "19.99",
  "currency": "USD"
}
```

### `shipment_updated`

```json
{
  "shipment_id": "shp_123",
  "status": "in_transit"
}
```

### `ping`

```json
{
  "message": "healthcheck"
}
```

La validación v0 debe ser estricta:

- tipo desconocido → rechazo;
- campo obligatorio ausente → rechazo;
- tipo incorrecto → rechazo;
- JSON malformado → rechazo;
- payload excesivamente grande → rechazo.

Recomendación inicial: rechazar también campos desconocidos adicionales si el coste de implementación es razonable, porque el objetivo del spike incluye validación estricta.

## 7. Códigos de respuesta

### `202 Accepted`

El webhook tiene firma válida, schema válido y fue aceptado por el pipeline.

`202` significa aceptado para procesamiento, no procesamiento completado.

### `400 Bad Request`

El webhook tiene JSON malformado, schema inválido, tipo de evento desconocido, tipos incorrectos o campos ausentes.

La respuesta debe indicar una razón general sin filtrar información sensible.

### `401 Unauthorized`

La firma no es válida o falta.

### `413 Payload Too Large`

El body supera el límite máximo definido.

Propuesta inicial: 32 KiB.

### `429 Too Many Requests`

El pipeline está lleno y el sistema aplica backpressure hacia el emisor.

Esto no es un error inesperado: es una respuesta intencional de protección.

## 8. Pipeline concurrente

El núcleo será un pipeline en memoria e in-process.

No se usará database queue como núcleo del fan-out en vivo, porque los workers de queue corren en otro proceso y no comparten memoria con las conexiones SSE del proceso web.

Flujo interno conceptual:

```text
POST ingest
  → verificar firma sobre bytes crudos
  → parsear/validar evento
  → intentar encolar en bounded queue
  → worker/pipeline interno consume
  → actualiza métricas
  → publica en fan-out SSE
  → guarda una muestra en ring buffer limitado
```

Capacidades iniciales propuestas:

```text
ingest queue capacity: 1024 eventos
broadcast capacity: 256 eventos
ring buffer: últimos 100 eventos aceptados
body max: 32 KiB
```

Estas cifras son puntos de partida, no verdades absolutas. Deben ser visibles en `/metrics`.

## 9. Política de backpressure

### En ingestión

Si la cola interna está llena:

- no encolar;
- responder `429`;
- incrementar la métrica `ingest_rejected_backpressure_total`.

### En consumidores SSE

Si un consumidor se retrasa:

- no bloquear al resto;
- permitir que pierda eventos de forma controlada;
- contabilizar lag/drops;
- si es viable, enviarle un evento SSE de tipo `lag` indicando cuántos eventos perdió.

## 10. Canales/tópicos

v0 tendrá pocos canales fijos:

```text
all
payments
shipments
system
```

Correspondencia conceptual:

- `payment_succeeded` → `payments` y `all`
- `shipment_updated` → `shipments` y `all`
- `ping` → `system` y `all`

Endpoint SSE propuesto:

```text
GET /api/webhooks/stream?channel=all
```

Si el canal es desconocido, responder `400 Bad Request`.

## 11. SSE y comportamiento en vivo

El stream podrá enviar eventos SSE con nombres útiles, por ejemplo:

```text
event: webhook.accepted
data: {...}

event: pipeline.metrics
data: {...}

event: consumer.lag
data: {"missed": 42}
```

No es obligatorio que todos existan desde la primera slice. Conceptualmente queremos diferenciar:

- eventos de negocio aceptados;
- métricas del sistema;
- señales de backpressure/lag.

Cuando un cliente SSE se desconecte:

- su suscripción debe limpiarse;
- no debe quedar una tarea viva indefinidamente;
- `active_subscribers` debe bajar.

## 12. Métricas

Endpoint propuesto:

```text
GET /api/webhooks/metrics
```

Formato JSON. No hace falta Prometheus para v0.

Dimensiones mínimas:

```json
{
  "ingest": {
    "accepted_total": 0,
    "rejected_total": 0,
    "rejected_by_reason": {
      "missing_signature": 0,
      "invalid_signature": 0,
      "malformed_json": 0,
      "invalid_schema": 0,
      "unknown_event_type": 0,
      "payload_too_large": 0,
      "backpressure": 0
    }
  },
  "pipeline": {
    "capacity": 1024,
    "depth": 0,
    "published_total": 0,
    "processed_total": 0
  },
  "sse": {
    "active_subscribers": 0,
    "events_sent_total": 0,
    "events_lagged_total": 0,
    "lagged_consumers_total": 0
  }
}
```

No hace falta que la forma sea exactamente esta, pero sí que estas dimensiones existan.

## 13. Dashboard Inertia

Ruta propuesta:

```text
GET /radar
```

La primera versión visual debe ser simple.

Debe mostrar:

- eventos aceptados;
- eventos rechazados;
- razones de rechazo;
- profundidad/capacidad del pipeline;
- suscriptores activos;
- eventos enviados;
- lag/drops;
- últimos eventos aceptados.

La UI debería actualizarse en vivo usando el stream SSE.

No objetivo visual v0:

- gráficas complejas;
- librerías de charts;
- autenticación;
- configuración visual;
- panel multiusuario.

Una pantalla oscura tipo operaciones/radar con números grandes es suficiente.

Posible extra posterior: botones para lanzar ráfagas de prueba desde la UI. Si existe, debe ser claramente tooling de desarrollo/spike.

## 14. Generación de carga

Mínimo:

- comandos `curl` documentados;
- script pequeño que calcule HMAC y envíe eventos válidos/inválidos.

Deseable en una fase posterior:

```text
POST /api/webhooks/test-burst
```

Con un body conceptual:

```json
{
  "count": 1000,
  "valid_ratio": 0.9,
  "channel_mix": "default"
}
```

Este endpoint no forma parte imprescindible de la primera slice y no debe parecer una feature de producción.

## 15. Persistencia

v0 no necesita base de datos para eventos.

Razonamiento:

- persistir cada evento convertiría la DB en cuello de botella;
- el objetivo es estudiar pipeline/backpressure/memoria;
- el ring buffer en memoria proporciona visibilidad suficiente.

Posible fase posterior:

- persistir agregados por minuto;
- persistir últimos eventos rechazados;
- persistir audit trail.

No v0.

## 16. Arquitectura de módulos propuesta

Guía inicial, no verdad final:

```text
src/
  http/handlers/
    webhook_ingestions.rs
    webhook_metrics.rs
    webhook_streams.rs
    webhook_radar.rs

  actions/
    webhooks.rs

  services/
    webhook_pipeline.rs

  support/
    webhooks.rs
```

### Responsabilidades

#### `webhook_ingestions.rs`

- traducir HTTP;
- obtener headers/body;
- llamar action;
- mapear resultado a status.

#### `actions/webhooks.rs`

- orquestar ingestión;
- verificar firma;
- parsear/clasificar;
- publicar al pipeline;
- devolver resultado de dominio.

#### `services/webhook_pipeline.rs`

- bounded queue;
- fan-out;
- métricas;
- suscriptores;
- ring buffer;
- política de lag/drop.

#### `support/webhooks.rs`

- enum de eventos;
- payload structs;
- rejection reasons;
- errores de dominio;
- constantes de canales.

### Regla de dependencias

```text
handler → action → service/support
```

La dirección inversa no debería existir. El pipeline no debería conocer `Request`, `Response`, Inertia ni conceptos HTTP.

## 17. Tests esperados

### Feature tests HTTP

1. firma válida + payload válido → `202`
2. firma ausente → `401`
3. firma incorrecta → `401`
4. JSON malformado → `400`
5. tipo de evento desconocido → `400`
6. campo ausente → `400`
7. tipo incorrecto en campo → `400`
8. payload demasiado grande → `413`
9. pipeline lleno → `429`

### Tests directos del pipeline

1. encolar hasta capacidad;
2. rechazar cuando está lleno;
3. publicar a varios suscriptores;
4. consumidor lento acumula lag;
5. consumidor rápido no se bloquea;
6. suscriptor desconectado se limpia;
7. ring buffer no excede capacidad.

### Tests/manuales de SSE

1. abrir dos `curl -N`;
2. publicar eventos;
3. cerrar uno;
4. comprobar que `active_subscribers` baja;
5. simular consumidor lento;
6. comprobar lag/drops.

## 18. Criterios de éxito

El spike será exitoso si:

- acepta eventos válidos firmados;
- rechaza correctamente tráfico inválido;
- la ingestión no crece en memoria de forma ilimitada;
- el pipeline comunica backpressure con `429`;
- un consumidor lento no bloquea a los demás;
- drops/lag son observables;
- el dashboard muestra actividad en vivo;
- el sistema se puede explicar sin decir “solo es una demo”.

## 19. Riesgos técnicos abiertos

1. Raw body para HMAC:
   - cómo accede Laravel Rust a los bytes exactos del request antes de parsear;
   - si conviene middleware, extractor o lectura directa en handler.

2. Estado global del pipeline:
   - forma idiomática en Laravel Rust de registrar/inyectar un servicio singleton;
   - inicialización al arrancar la app.

3. SSE:
   - cómo conectar `EventStream` limpiamente con un stream dinámico de broadcast.

4. Cancelación:
   - confirmar que al cerrar una conexión SSE se cancela la suscripción y no quedan tareas colgadas.

5. Testing del pipeline lleno:
   - puede requerir capacidades configurables bajas en tests para no depender de timing.

## 20. Slices de implementación

### Slice 0 — seguridad del trabajo

- brief/ADR inicial;
- git local inicializado;
- commit base.

### Slice 1 — ingestión correcta

- endpoint;
- HMAC;
- validación estricta;
- respuestas `202/400/401/413`;
- contadores básicos;
- tests.

Todavía no hace falta SSE ni dashboard.

### Slice 2 — pipeline bounded

- queue in-memory;
- worker/pipeline interno;
- capacidad;
- `429` por backpressure;
- métricas pipeline;
- tests directos.

### Slice 3 — fan-out SSE

- canales fijos;
- stream SSE;
- suscriptores activos;
- lag/drop observado;
- limpieza al desconectar.

### Slice 4 — dashboard Inertia

- página `/radar`;
- métricas iniciales;
- actualización en vivo;
- últimos eventos.

### Slice 5 — herramientas de presión

- script de firma;
- generador de ráfagas;
- escenarios documentados de consumidor lento;
- mediciones con `docker stats`.

## 21. Decisiones explícitas de v0

1. Firma v0 sin anti-replay: se firma solo `raw_body`. Timestamp/nonce/anti-replay quedan fuera de la primera versión y deben tratarse como trabajo posterior.
2. No usar database queue para fan-out en vivo: el pipeline central será in-memory e in-process.
3. Dashboard simple antes que dashboard bonito: el valor está en observar presión/backpressure, no en gráficas complejas.
