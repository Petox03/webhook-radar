# ADR 0002 — HMAC sobre raw body

Fecha: 2026-12-03
Estado: aceptado

## Contexto

Los webhooks firmados suelen calcular su HMAC sobre los bytes exactos del cuerpo HTTP. Dos documentos JSON semánticamente equivalentes pueden tener representaciones distintas por espacios, orden de propiedades, encoding o formato numérico.

Si el servidor parsea JSON y luego lo vuelve a serializar para verificar la firma, puede obtener bytes distintos a los que firmó el emisor. Eso produciría rechazos incorrectos o, peor, ambigüedad sobre qué se ha autenticado realmente.

En Laravel Rust, la validación cómoda mediante `Valid<T>` consume y parsea el body. Por tanto, no podemos asumir que ese mecanismo por sí solo es suficiente para verificar HMAC correctamente.

## Decisión

La verificación HMAC se hará siempre sobre los bytes exactos del body HTTP, antes de parsear/validar el JSON.

El flujo obligatorio será:

```text
leer bytes crudos del body
→ verificar HMAC sobre esos bytes
→ parsear JSON
→ validar schema/tipos
→ clasificar evento
→ intentar encolar
```

La firma v0 será:

```text
HMAC_SHA256(secret, raw_body)
```

representada como hexadecimal en `X-Webhook-Signature`.

## Reglas derivadas

1. Ninguna implementación debe calcular la firma sobre JSON re-serializado.
2. La validación de schema es independiente de la autenticación del payload.
3. Una firma correcta no convierte válido un JSON malformado o un schema incorrecto.
4. Una firma incorrecta debe impedir que el payload entre al pipeline, aunque el JSON sea válido.
5. El secret no debe commitearse ni mostrarse en logs/respuestas.

## Consecuencias

### Positivas

- Se respeta la semántica real de firmas webhook.
- Se evita una clase completa de errores por normalización/serialización JSON.
- La separación entre autenticación y validación queda clara.

### Negativas / riesgos

- Puede ser necesario investigar una API menos cómoda que `Valid<T>` para acceder al body crudo.
- El body no debería leerse dos veces de forma inconsistente; la implementación debe preservar los bytes para el parseo posterior.
- v0 no incluye timestamp/nonce, así que no protege contra replay.

## Trabajo posterior esperado

Una versión posterior debería valorar:

- `X-Webhook-Timestamp`;
- `X-Webhook-Id` o nonce;
- ventana temporal máxima;
- rechazo de replays;
- inclusión del timestamp en el material firmado.

## Alternativas descartadas

### Parsear y re-serializar antes de verificar

Descartada porque puede cambiar los bytes y romper la semántica de la firma.

### Confiar solo en validación tipada

Descartada porque validación y autenticación son propiedades distintas. Un payload puede estar bien formado y aun así no ser auténtico.
