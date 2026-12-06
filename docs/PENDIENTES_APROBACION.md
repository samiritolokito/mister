# Pendientes que requieren aprobación o secretos

Estado del código: lo que **no** depende de decisiones externas ya está hecho.
Este documento lista lo que queda abierto, con la recomendación técnica y lo
que se necesita para cerrarlo.

## 1. Decisiones senior §5 (PLAN_MISTER)

| # | Pregunta | Implementación actual (supuesto) | Qué falta |
|---|---|---|---|
| §5.1 | Backend propio **A/B/C** | **(A)** `shelf` embebido + SQLite WAL en el mismo proceso; `bin/mister_server.dart` permite el supuesto (B) sin cambiar el dominio | Firmar **(A)** o indicar (B)/(C); si es (B), definir despliegue y descubrimiento LAN |
| §5.2 | Contrato/canal de `AsignacionEstado` | `POST /api/asignaciones/estado` con `{origen, ordenId?, ordenOrigen?, asignacionId, estado, items[], actualizadoEn}`; idempotente por fecha | Confirmar campos/estados y el canal real (API, webhook, polling o archivo). Hoy solo existe el endpoint pull |
| §5.3 | Reserva parcial | Confirmado: Mister asigna lo disponible y deja el resto pendiente; inventario de Almacén **read-only** | Ninguna si se mantiene |
| §5.4 | Sync de OT desde Almacén + credencial de brigada | Ingesta explícita (`OtService.ingestarDesdeAlmacen`) sin polling; la recepción la registra un usuario de Mister o la brigada con el token de sesión | Confirmar canal/periodicidad/idempotencia y si la brigada tendrá credencial propia para `mister.recepcion` |
| §5.5 | Sync de brigadas | Lectura desde `/api/brigades` + store propio; **no** se escribe a Almacén | Confirmar periodicidad y si se permite `POST/PUT /api/brigades` desde Mister (hoy prohibido) |

Recomendación: mantener §5.1(A), §5.2 API pull, §5.4 ingesta manual y §5.5 solo
lectura hasta que Almacén exponga un canal push estable.

## 2. Builds firmados de tienda (bloqueado por secretos)

El release `v1.0.0` publica builds **debug / sin firma**. Para firmar hacen falta
materiales que no deben vivir en el repositorio:

- **Android**: keystore `.jks` en base64 + `KEYSTORE_PASSWORD`, `KEY_ALIAS`,
  `KEY_PASSWORD` como *secrets* de GitHub. Con eso se puede añadir un job que
  genere APK y AAB release.
- **iOS**: certificado de distribución + provisioning profile (o App Store
  Connect API key). Sin cuenta de desarrollador no hay build firmado.
- **Windows/macOS**: firma de código opcional (certificado Authenticode /
  Developer ID + notarización).

Cuando existan esos secretos se puede crear un workflow **manual**
(`workflow_dispatch`) de release firmado sin tocar el build debug actual. Falta
tu confirmación y los secretos; no se hardcodea nada.

## 3. Cámara QR nativa (PL.1)

La importación de `mister.solicitud` funciona hoy pegando el JSON o por captura
manual. Falta el escáner de cámara, que requiere **nueva dependencia**
(`mobile_scanner` o equivalente) y permisos de cámara. Regla del proyecto: no
agregar dependencias sin aprobación. Alternativa sin dependencia: el selector de
archivos del sistema (`file_picker` también es dependencia).

## 4. Golden snapshots (K.3)

`matchesGoldenFile` está disponible sin dependencias nuevas, pero los píxeles
dependen del renderer/plataforma (Windows vs Linux de CI). Opciones:

1. Generar y comparar solo en CI Linux (job dedicado), aceptando que local no
   valide goldens.
2. Añadir `golden_toolkit`/fuentes empaquetadas (nueva dependencia de desarrollo).
3. Dejarlos fuera de CI y usarlos solo como revisión manual.

Recomendación: opción 1 con un job dedicado cuando se apruebe; hoy no se añaden
goldens para no romper CI entre plataformas.

## 5. Cerrado en este paso (no requiere aprobación)

- **PL.2 UI**: `OutboxSync` (`lib/core/outbox_sync.dart`) reenvía la cola FIFO a
  `/api/recepcion` y `/api/solicitudes`. La recepción se encola automáticamente
  si falla la red; la pestaña OT muestra el contador pendiente, reintenta al
  arrancar/refrescar y con "Reintentar ahora". El cierre de OT no se encola
  porque depende de una recepción confirmada por el servidor.
