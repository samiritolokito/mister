# Plan Mister — propuesto por el senior

> Estado: propuesto, pendiente de revisión. Generado antes de tocar código.
> Contexto hermano: `E:\samir\Almacen` (docs/API.md, ARQUITECTURA.md, FLUJOS.md).

## 1. Rol y arquitectura

**Mister = "el Tercero" del diagrama de Almacén + capa nueva entre brigada y almacén.**

```
Brigada ──solicitud de materiales (archivo/QR)──▶ Mister ──(OT origen Mister|Almacén)──▶ asignación
                                                     │ concilia con Almacén (inventario read-only)
                                                     │ estado de asignación originado por Mister y Almacén
                                                     ▼
Brigada ──notifica recepción (archivo/QR/manual)─▶ Mister ──▶ CIERRE inmutable (append-only + SHA-256)
```

### Decisiones fijadas
- **La OT puede originarse en Mister o en Almacén.** Mister la normaliza en su propio modelo (`origen: mister|almacen`); no asume autoridad única.
- **Backend propio** de Mister (no es solo cliente de Almacén). Ver §1.1.
- Brigada → Mister: **archivo / QR** (offline, estilo `.mibrigada`).
- Conciliación con Almacén: **inventario solo lectura** (`GET /api/inventory/stock`); compara **disponible** = stock − reservas.
- Sin stock suficiente: **reservar parcial + dejar resto pendiente**.
- **Estado de la operación de asignación a la brigada originado por ambos** (Mister y Almacén); Mister lo recibe, normaliza y unifica. (Contrato; ver §3.3.)
- **Cierre solo si la brigada notifica recepción** (no exige confirmación extra de Almacén).
- **Cierre inmutable:** append-only, sin editar/borrar; **hash chain SHA-256** (como `audit_events` de Almacén).
- Brigada: **store propio de Mister + sync con `/api/brigades` de Almacén**.
- Mister se autentica en Almacén como **usuario propio `supervisor`** (`POST /api/auth/login`, bearer; renueva token).
- **Plataformas: todas** (Android, iOS, Windows, macOS, Linux, web). Un solo proyecto.
- **Idioma:** español en UI; mensajes de error claros.

### 1.1 Arquitectura recomendada (supuesto (A))
Mister embebe su **propio servidor + SQLite** (mismo patrón que Almacén `shelf`+WAL) **y** opera como cliente HTTP de Almacén:
- **Crea y guarda OT propias (origen Mister).** Y **ingiere/sincroniza OT originadas en Almacén**, normalizándolas. La OT puede originarse en ambos.
- Origina estado de asignación (Mister) **y** lo recibe de Almacén; unifica.
- Lee inventario/brigadas de Almacén.
- No escribe inventario en Almacén (read-only).
- Puede exponer su propia API para brigadas (archivo/QR + recepción) y para kilo code.
> Si en realidad quieres (B) servicio aparte no embebido, o (C) solo store sin sincronizar OT de Almacén, es solo cambiar el entrypoint; el dominio no cambia. Ver pregunta abierta §5.

## 2. Revisión de lo existente en `E:\samir\Mister`

- Flutter 3.50.1 / Dart 3.14.0; paquete `mister` 1.0.0+1.
- `material_ui ^1.1.0`, `http`, `shared_preferences`, `provider`, `cupertino_icons`. Dev `flutter_lints`.
- Todas las plataformas generadas; **un solo `main.dart`** (no hay `main_mobile`/`main_desktop`).
- Código mínimo:
  - `lib/main.dart`: `MisterApp` + `AppState`; login `POST /api/auth/login`; token + `base_url` en `SharedPreferences`; `Root`.
  - `lib/core/api_service.dart`: `get/post/put`; bearer; JSON. **Sin** `delete`, timeout, errores tipados, renovación; `clear()` no borra `base_url`; `_u` no normaliza URL.
  - `lib/screens/login_screen.dart`; `lib/screens/dashboard_screen.dart` (`GET /api/dashboard`; sin manejo de error).
  - `lib/models/`, `lib/widgets/` **vacías**. README plantilla. `test/widget_test.dart` trivial.
- Baseline: `flutter test` **pasa**; `flutter analyze` **código 1** por 3 `info`:
  `package:flutter/material.dart` **deprecado** → `package:material_ui/material_ui.dart`.
- git limpio, 1 commit `Initial Mister app`, remoto `github.com/samiritolokito/mister`.

## 3. Contrato con Almacén (existente) vs lo que falta

### 3.1 Ya existe en Almacén (reutilizable)
- `POST /api/auth/login`, `POST /api/auth/logout`, `GET /api/me`.
- `GET /api/dashboard` (`workOrdersByStatus`,`stockAlerts`,`dispatchesToday`,...). (Mister lo usa hoy.)
- **Inventario read-only:** `GET /api/inventory/stock?query=`, `GET /api/inventory/movements`.
- **Brigadas:** `GET/POST/PUT /api/brigades`. Terceros `/api/third-parties`.
- **OT en Almacén (origen Almacén, se reutiliza/ingiere):** `/api/work-orders*`. Despachos `/api/dispatches*`. **Mister también crea OT propias.**
- Inmutabilidad/hash chain: `audit_events`, `POST /api/audit/verify`, `GET /api/verify?code=`.
- Roles `admin/supervisor/operador`; token bearer 12 h; LAN `:8787`.
- Patrón offline archivo/QR `.mibrigada` + acuse (referencia para brigada↔Mister).

### 3.2 Lo que NO existe en Almacén hoy
- **Canal dedicado** para el estado de asignación a la brigada hacia/desde Mister. El estado puede **originarse en Mister o en Almacén**; hoy no hay transporte explícito (API/webhook/archivo) ni esquema acordado. (OT en Almacén existe; OT en Mister también.)
- Canal Mister↔brigada por red (hoy Mi Brigada es offline/archivo).

### 3.3 Contrato nuevo propuesto (Mister)
**Solicitud de materiales (brigada → Mister)** `mister.solicitud` v1:
```json
{
  "format": "mister.solicitud", "version": 1,
  "solicitudId": "...", "brigadaId": "...", "generadoEn": "ISO-8601",
  "items": [{ "sku": "CEM-42", "nombre": "...", "unidad": "SACO", "cantidadMilli": 48000 }],
  "notas": ""
}
```
**Notificación de recepción (brigada → Mister)** `mister.recepcion` v1:
```json
{
  "format": "mister.recepcion", "version": 1,
  "ordenId": "...", "solicitudId": "...", "brigadaId": "...",
  "recibidoPor": "...", "recibidoEn": "ISO-8601",
  "items": [{ "sku": "CEM-42", "cantidadMilli": 48000, "recibidoMilli": 48000 }]
}
```
**Estado de asignación** `AsignacionEstado` (**originado por Mister y por Almacén**; ambos emiten):
`{ origen(mister|almacen), ordenId?, ordenOrigen?, asignacionId, estado, items[], actualizadoEn }`. `estado ∈ {pendiente, reservada, en_preparacion, asignada, enviada, no_disponible}`. **Esquema/canal a confirmar.**

## 4. Modelo de dominio (Mister, backend propio)

- `Brigada` (sync con Almacén): `id`, `nombre`, `responsable`, `contacto`, `activa`, `almacenId?`, `notas`.
- `SolicitudMaterial`: `id`, `brigadaId`, `origen(archivo|qr|manual|api)`, `estado`, `items[]`, `creadaEn`, `hash`, `archivoOrigen?`.
- `SolicitudItem`: `sku`, `nombre`, `unidad`, `cantidadMilli`, `notas`.
- `OrdenTrabajo`: `id`, `folio`, `brigadaId`, `solicitudId?`, `descripcion`, `scheduledFor`, `estado`, `items[]`, `creadaEn`, `hash`, **`origen(mister|almacen)`**, `almacenRef?`.
- `OtItem`: `sku`, `nombre`, `unidad`, `cantidadMilli`, **`asignadaMilli`**, **`recibidaMilli`**, `pendienteMilli`.
- `Asignacion`: `id`, `ordenId`, `brigadaId`, `estado`, `items[]`, `almacenRef?`, `actualizadaEn`, **`origen(mister|almacen)`**. (+ `AsignacionEstado` emitido por ambos.)
- `Conciliacion`: `ordenId`, `itemSku`, `solicitadoMilli`, `disponibleMilli`, `asignadoMilli`, `pendienteMilli`, `resultado(completo|parcial|sin_stock)`.
- `Recepcion`: `id`, `ordenId`, `brigadaId`, `recibidoPor`, `recibidoEn`, `items[]`, `hash`.
- `AuditEvent` (append-only + hash chain): `seq`, `occurredAt`, `actor`, `action`, `entityType`, `entityId`, `payload`, `prevHash`, `hash`. `GENESIS`=64 ceros. `hash=SHA-256(prev+\n+seq+\n+occurred+\n+actor+\n+action+\n+entityType+\n+entityId+\n+payloadCanonico)`.
- `InventarioItem` (espejo read-only de Almacén): `productId`,`sku`,`nombre`,`unidad`,`stockMilli`,`reservadoMilli`,`disponibleMilli`,`minStockMilli`,`syncEn`.

### 4.1 Estados de la OT (Mister)
```
solicitud_recibida → conciliada → orden_creada → asignacion_enviada → asignacion_recibida → recibida → CERRADA(inmutable)
                                                                                    ↑ resto pendiente: PARCIAL
```
- **Cierre** al registrar `Recepcion` completa de la brigada (o acordar cierre parcial explícito). Una vez `CERRADA`, no se edita; cualquier corrección = **nuevo evento/nota**, nunca mutación. La `Recepcion` y el `Cierre` son append-only + hash.

## 5. Preguntas abiertas (confirmar; no bloquean empezar T0/T1)
1. **Backend propio (A/B/C)** — mi supuesto (A). Ver §1.1. (Aclarado: OT puede originarse en Mister **o** Almacén; falta confirmar embebido vs servicio aparte.)
2. **Estado de asignación**: originado por **ambos** (Mister y Almacén). ¿Contrato real (`AsignacionEstado`: campos/valores) y canal (API/webhook/polling/archivo)? Hoy no hay transporte/esquema explícito. ¿Cómo se unifica y se evita duplicado/conflicto?
3. **Reserva parcial**: **confirmado = mi supuesto.** Asignación propia de Mister sin reservar stock en Almacén; inventario read-only; resto queda pendiente.
4. **Sync OT Almacén↔Mister**: ¿canal/periodicidad/idempotencia para ingerir OT originadas en Almacén sin duplicar?
4. **Credencial de brigada** para notificar recepción a Mister (archivo/QR vs usuario en Mister). 
5. **Sync de brigadas**: ¿periodicidad/`POST /api/brigades` hacia Almacén, o solo leer de Almacén + guardar copia?

## 6. Tareas (listas para kilo code y/o mis subagentes)

Leyenda **[∥]** = independiente/paralelizable. **[→]** = depende de tareas previas. **[S]** = senior revisa.
Cada tarea: objetivo, entregable, criterio de aceptación, `flutter analyze`+`flutter test` verdes, sin tocar lo ajeno.

### Bloque T0 — higiene base **[∥]**
- **T0.1** Migrar `package:flutter/material.dart` → `package:material_ui/material_ui.dart` en `main.dart`, `login_screen.dart`, `dashboard_screen.dart`. Limpiar `flutter analyze` (0 issues). *(No cambiar lógica.)*
- **T0.2** README real de Mister: rol, arquitectura, run/build, contrato con Almacén, entrypoints. Quitar plantilla.
- **T0.3** `analysis_options.yaml` revisar; `dart format`. Añadir CI (`flutter analyze`, `flutter test`, `flutter build` por plataforma) **[opcional]**.

### Bloque T1 — núcleo HTTP/estado **[∥ tras T0.1]**
- **T1.1** `ApiService` robusto: `get/post/put/delete`, `Uri` correcto, normalizar `baseUrl` (sin `/` final), `timeout`, **errores tipados** (`ApiException` con `statusCode`,`code`,`message`), `Content-Type`, bearer, `postLogout`, no persistir nulls, `clear()` limpia `base_url`+`token`. Unit tests con cliente fake.
- **T1.2** **Auth/sesión Mister**: `login`, `logout` contra `/api/auth/logout`, restaurar sesión, expirar token, `GET /api/me`, rol. `AppState` limpio. **[→T1.1]**
- **T1.3** **Capa Almacén** `AlmacenClient` (token supervisor propio, renovación, reintento 401): `stock`, `movements`, `brigades`, `dashboard`, health. Solo lectura. **[→T1.1]**

### Bloque INVENTARIO (read-only) **[→T1.3]**
- **INV.1** Modelo `InventarioItem` + parseo. **[∥]**
- **INV.2** `InventarioRepository`: cache local (SQLite/prefs), sync `GET /api/inventory/stock`, `movements`, `syncEn`, offline read. **[→INV.1,T1.3]**
- **INV.3** Pantalla **Inventario**: lista, búsqueda, filtro, disponible/reservado/min, alertas stock, pull-to-refresh, estado sync. **[→INV.2]**
- **INV.4** **Conciliación**: `conciliar(solicitud, inventario) -> resultados` (completo/parcial/sin_stock), `asignadoMilli`, `pendienteMilli`. Unit tests. **[→INV.1]** **[S]**

### Bloque BRIGADAS **[→T1.3]**
- **BR.1** Modelo `Brigada`. **[∥]**
- **BR.2** `BrigadaRepository`: store propio + sync `/api/brigades`, upsert, marcar origen. **[→BR.1,T1.3]**
- **BR.3** Pantalla **Brigadas**: lista, detalle, CRUD local, sync, estado. **[→BR.2]**

### Bloque backend propio Mister **[→T1.1]**
- **BE.1** Servidor embebido `shelf` + SQLite WAL (esquema `mister`), `BEGIN IMMEDIATE`, `PRAGMA foreign_keys`. **[S]**
- **BE.2** Esquema + triggers **append-only + no borrado** para `audit_events`, `recepcion`, `cierre`; inmutabilidad `CERRADA`. **[S]**
- **BE.3** `MisterAuditService`: hash chain SHA-256 canónico (igual que Almacén), `verifyChain`, evento por operación, transacción con documento. Reutilizar `canonical_json`/`hashing` de Almacén como referencia. **[S]**
- **BE.4** API Mister: `GET/POST` solicitudes, OT, asignaciones, recepción, `GET timeline`, `GET /api/audit/verify`. **[→BE.1..3]**

### Bloque SOLICITUDES + OT + ASIGNACIÓN + CIERRE **[→INV,BR,BE]**
- **SO.1** Importar **archivo/QR** `mister.solicitud` → `SolicitudMaterial` (+evidencia original, SHA-256). **[∥ tras modelo]**
- **SO.2** Pantalla recepción de solicitud + validación. 
- **OT.1** Crear **OT Mister** desde solicitud (+conciliación), folio, `scheduledFor`, items. 
- **OT.2** **Asignar recursos** a brigada; `asignadaMilli` por item; resto `pendiente`. 
- **OT.3** Recibir **estado de asignación de Almacén** (`AsignacionEstado`) y actualizar `Asignacion`. **[contrato §3.3]**
- **CL.1** Registrar **notificación de recepción** (archivo/QR `mister.recepcion` o manual) de la brigada. 
- **CL.2** **Cierre inmutable**: solo si brigada notifica recepción; `CERRADA`; append-only + hash; bloquear edición; corrección = nuevo evento. **[S]**
- **CL.3** Historial/timeline de OT + verificación de cadena. 

### Bloque PLATAFORMAS **[→MVP]**
- **PL.1** Android + iOS + Windows + macOS + Linux + web; layouts móvil/escritorio; permisos (cámara QR, internet, red local). 
- **PL.2** **Offline capaz**: cache inventario/brigadas, cola de salida para recepción, sync al reconectar. (Evaluar.) 

### Bloque kilo code / calidad **[∥]**
- **K.1** **Preparar tareas** (este documento + `docs/TAREAS_KILO.md`) para kilo code. 
- **K.2** Asignar **[∥]** a subagentes junior: T0.1/T0.2, INV.1/BR.1, contrato JSON schemas, tests; senior revisa **[S]**. 
- **K.3** Tests: unit (conciliación, hash chain, parsers), widget, integración; golden. Cobertura. 
- **K.4** `flutter analyze`/`format`/`test` en CI. 

## 7. MVP acordado: **T0 + T1 + inventario + brigadas**
1. T0.1/T0.2; T1.1/T1.2/T1.3. 
2. INV.1–INV.4 (inventario read-only + conciliación). 
3. BR.1–BR.3 (brigadas sync). 
4. (Base preparada para SO/OT/CL y BE; no necesariamente completo en MVP.)

## 8. Reglas de oro heredadas (no romper)
- Inmutabilidad append-only + hash; no se borra; correcciones = nuevo evento. 
- Mister **no es autoridad de inventario**; Almacén lo es; inventario read-only. 
- **OT puede originarse en Mister o en Almacén**; Mister normaliza. **Estado de asignación originado por ambos.** **Reserva parcial propia.**
- Cantidades enteras en **milésimas**; dinero enteros en centavos; nunca `double`. 
- `flutter analyze` + `flutter test` verdes por tarea. 
