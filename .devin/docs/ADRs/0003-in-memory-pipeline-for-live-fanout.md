# ADR 0003 — Pipeline in-memory para fan-out en vivo

Fecha: 2026-12-03
Estado: aceptado

## Contexto

Uno de los objetivos centrales del spike es observar backpressure, fan-out y comportamiento de consumidores lentos en tiempo real. Para ello necesitamos que los eventos aceptados puedan circular por un pipeline concurrente conectado directamente con clientes SSE.

Laravel ofrece colas durables, pero los workers de queue se ejecutan como procesos separados. Si un webhook se procesa en `queue:work`, ese worker no comparte memoria con el proceso web que mantiene abiertas las conexiones SSE. Por tanto, una cola durable no puede ser el mecanismo principal del fan-out en vivo sin introducir otro bus intermedio.

Además, si todo el trabajo se externaliza a una cola durable, el spike dejaría de observar precisamente lo que quiere estudiar: concurrencia in-process, colas acotadas, lag de consumidores y memoria.

## Decisión

El núcleo del pipeline de `webhook-radar` será in-memory e in-process dentro del proceso web.

El pipeline deberá:

- tener capacidad acotada;
- rechazar ingestión con `429` cuando esté lleno;
- actualizar métricas;
- publicar eventos hacia suscriptores SSE;
- mantener como máximo un ring buffer limitado de eventos recientes;
- hacer visible el lag/drop de consumidores lentos.

No se usará database queue como núcleo del fan-out en vivo en v0.

## Consecuencias

### Positivas

- Podemos observar directamente backpressure y cancelación.
- El sistema es autocontenido y más simple de ejecutar.
- La memoria y las colas pueden acotarse de forma explícita.
- Un consumidor lento puede estudiarse sin infraestructura distribuida.
- Se evita simular una arquitectura más robusta de lo que realmente es el spike.

### Negativas / riesgos

- Los eventos se pierden al reiniciar el proceso.
- No hay durabilidad ni reintentos.
- El diseño no escala horizontalmente.
- El proceso web asume trabajo concurrente que en un sistema productivo podría separarse.
- Hay que diseñar bien la inicialización y propiedad del estado compartido.

## Alternativas consideradas

### Database queue como núcleo

Descartada para v0 porque el worker corre en otro proceso y no comparte memoria con los clientes SSE. Introducirla como núcleo ocultaría el comportamiento que queremos observar o exigiría añadir Redis/otro bus demasiado pronto.

### Redis/pub-sub como núcleo

Descartada para v0 por exceso de infraestructura para un spike autocontenido. Puede ser una evolución posterior si el experimento crece.

### Procesar todo inline en el request

Descartada porque acoplaría la latencia del emisor al procesamiento/fan-out y dificultaría observar backpressure de forma clara.

## Trabajo posterior posible

Si el spike evoluciona, pueden añadirse:

- persistencia de agregados o auditoría;
- jobs durables para trabajo pesado posterior a la aceptación;
- Redis/pub-sub para multi-proceso;
- métricas exportables;
- autenticación y aislamiento por canal.

Esa evolución no invalida esta decisión: v0 busca precisamente estudiar un pipeline in-process acotado.
