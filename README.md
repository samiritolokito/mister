# Mister

Aplicación Flutter de **Mister**: el **tercero** entre la **brigada** y **Almacén**.
Paquete `mister` v`1.0.1+2`. Interfaz en **español**. Un solo proyecto Flutter para todas las plataformas.

## Nombre y rol

**Mister = «el Tercero»** del diagrama de Almacén + capa nueva entre brigada y almacén.

```
Brigada ──solicitud de materiales (archivo/QR)──▶ Mister ──(OT origen Mister|Almacén)──▶ asignación
                                                     │ concilia con Almacén (inventario read-only)
                                                     │ estado de asignación originado por Mister y Almacén
                                                     ▼
Brigada ──notifica recepción (archivo/QR/manual)─▶ Mister ──▶ CIERRE inmutable (append-only + SHA-256)
```

Decisiones fijadas (ver `docs/PLAN_MISTER.md`, §1):

- **La OT puede originarse en Mister o en Almacén**; Mister la normaliza (`origen`). No asume autoridad única.
- **Mister no es autoridad de inventario**; Almacén lo es. Inventario **read-only**.
- Brigada → Mister: **archivo / QR** (offline, estilo `.mibrigada`).
- Conciliación con Almacén: `GET /api/inventory/stock`, compara **disponible = stock − reservas**.
- Sin stock suficiente: **reservar parcial + dejar resto pendiente**.
- **Cierre solo si la brigada notifica recepción** (no exige confirmación extra de Almacén).
- **Cierre inmutable:** append-only, sin editar/borrar; **hash chain SHA-256**; correcciones = nuevo evento, nunca mutación.
- **Cantidades enteras en milésimas** (`cantidadMilli`, etc.); dinero entero en centavos; **nunca `double`**.
- Brigada: **store propio de Mister + sync** con `/api/brigades` de Almacén.

## Arquitectura

### App Flutter (estado actual del código)

**Un solo proyecto Flutter** para todas las plataformas, con **un único `lib/main.dart`** (no hay `main_mobile`/`main_desktop`):

```
lib/
├── main.dart                  # MisterApp + Root (composición; sin lógica HTTP)
├── core/
│   ├── api_service.dart       # ApiService HTTP + ApiException: get/post/put/delete, timeout, URL normalizada
│   ├── auth_service.dart      # login/logout/restoreSession/me/rol (T1.2)
│   ├── app_state.dart         # AppState (sesión + repositorios cableados)
│   ├── almacen_client.dart    # AlmacenClient read-only de Almacén + renovación 401 (T1.3)
│   ├── inventario_repository.dart  # cache read-only + sync de inventario (INV.2)
│   ├── brigada_repository.dart     # store propio de brigadas + sync (BR.2)
│   ├── conciliacion.dart      # conciliación pura completo|parcial|sin_stock (INV.4)
│   ├── canonical_json.dart    # JSON canónico (claves ordenadas, UTC ISO-8601) (BE.3)
│   ├── hashing.dart           # SHA-256 + hash chain de auditoría (BE.3)
│   ├── solicitud_parser.dart  # parser estricto mister.solicitud v1 + hash de evidencia (SO.1)
│   ├── recepcion_parser.dart  # parser estricto mister.recepcion v1 (CL.1)
│   ├── ot_service.dart        # OT: crear/ingerir/asignar/estado/cierre (OT.1–OT.3, CL.2)
│   ├── ot_api.dart            # cliente HTTP de OT/asignación/recepción/cierre/historial (UI)
│   ├── outbox.dart            # cola de salida offline FIFO + reintentos (PL.2)
│   ├── outbox_prefs.dart      # persistencia de la outbox en SharedPreferences (PL.2)
│   ├── outbox_sync.dart       # reenvío de la cola + indicador observable en UI (PL.2)
│   └── formato.dart           # milésimas int → texto (sin double)
├── models/
│   ├── inventario_item.dart   # espejo read-only de Almacén (INV.1)
│   ├── brigada.dart           # Brigada (BR.1)
│   ├── solicitud_item.dart    # SolicitudItem (DOM.1; compartido con conciliar)
│   ├── solicitud_material.dart# SolicitudMaterial + OrigenSolicitud (DOM.1)
│   ├── ot_item.dart           # OtItem; pendiente derivado (DOM.1)
│   ├── orden_trabajo.dart     # OrdenTrabajo + EstadoOrden §4.1 (DOM.1)
│   ├── asignacion_item.dart   # AsignacionItem (DOM.1)
│   ├── asignacion_estado.dart # AsignacionEstado + EstadoAsignacion (DOM.1)
│   ├── asignacion.dart        # Asignacion (DOM.1)
│   ├── recepcion.dart         # Recepcion + RecepcionItem (DOM.1)
│   ├── cierre.dart            # Cierre + EstadoCierre (DOM.1)
│   ├── audit_event.dart       # AuditEvent append-only + hash chain (BE.3)
│   ├── origen.dart            # OrigenRegistro mister|almacen
│   └── model_json.dart        # utilidades JSON (int estricto, UTC, alias)
├── repositories/
│   └── solicitud_repository.dart # importación idempotente + evidencia (SO.1)
├── screens/
│   ├── login_screen.dart      # login: Servidor + Usuario + Clave → POST /api/auth/login
│   ├── dashboard_screen.dart  # dashboard: GET /api/dashboard
│   ├── inventario_screen.dart # lista, búsqueda, alertas, refresh (INV.3)
│   ├── brigadas_screen.dart   # lista, detalle, CRUD local, sync (BR.3)
│   ├── ordenes_screen.dart    # lista OT + alta desde solicitud + nueva solicitud
│   ├── orden_detalle_screen.dart # asignar/recepción/cierre/historial de una OT
│   ├── solicitud_screen.dart  # importar/validar/enviar mister.solicitud (SO.2)
│   ├── timeline_screen.dart   # historial OT + badge de cadena (CL.3)
│   └── cuenta_screen.dart     # sesión, servidor, cerrar sesión
├── server/
│   ├── db.dart                # SQLite WAL + FK + migraciones (user_version) (BE.1/BE.2)
│   ├── mister_audit_service.dart # append/verifyChain SHA-256 (BE.3)
│   ├── routes.dart            # API /api: solicitudes, OT, asignaciones, recepción, auditoría (BE.4)
│   └── mister_server.dart     # shelf + shelf_router; /health + monta /api (BE.1/BE.4)
└── widgets/
    └── app_shell.dart         # responsive: NavigationBar (móvil) / NavigationRail (escritorio)
assets/sql/001_mister_schema.sql  # esquema 001: infraestructura (settings)
assets/sql/002_mister_domain.sql  # esquema 002: dominio + triggers append-only (BE.2)
docs/schemas/                   # JSON Schema de contratos + ejemplos válidos/inválidos (CT.1)
bin/mister_server.dart         # entrypoint del servidor fuera de la app (supuesto B)
test/                          # 386 tests: core/, contracts, integration, models, repositories, screens, server
```

- **Estado:** `AppState` (`ChangeNotifier` vía `provider`) vive en `lib/core/app_state.dart`; `init()` restaura
  sesión (`restoreSession` + `GET /api/me`), `login(url, user, pass)`, `logout()` y `expire()` (401). `Root`
  decide login/dashboard; `main.dart` solo compone.
- **HTTP:** `ApiService` (`package:http`): `get/post/put/delete`, `timeout`, **`ApiException` tipada**
  (`statusCode`, `code`, `message`, `details`), `baseUrl` normalizada, `postLogout`, `clear()` limpia
  `base_url`+`token`. Claves en prefs: `base_url`, `token` (nunca la clave).
- **Almacén (read-only):** `AlmacenClient` (`stock`, `movements`, `brigades`, `dashboard`, `health`, `me`) con
  `credentialsProvider` para renovar el token y **reintentar una vez en 401**; no escribe inventario.
- **Tema:** Material 3, `colorSchemeSeed` indigo, `uses-material-design`; imports ya migrados a
  `package:material_ui/material_ui.dart` (**T0.1** hecho).

### Arquitectura objetivo (parcial: MVP de lectura ya implementado)

**Backend propio de Mister** (no es solo cliente de Almacén), supuesto (A) del plan:

- **Servidor embebido `shelf` + SQLite WAL** (mismo patrón que Almacén), esquema `mister`, `BEGIN IMMEDIATE`, `PRAGMA foreign_keys`. **BE.1 hecho.** `MisterDatabase` + `MisterServer` con `GET /health`; `bin/mister_server.dart` para el supuesto (B).
- **Append-only + no borrado** (triggers) para `audit_events`, `recepcion`, `cierre`; inmutabilidad de `CERRADA`. **BE.2 hecho.** `assets/sql/002_mister_domain.sql` + migración v1→v2 en `MisterDatabase`; 13 tests de ejecución real de triggers.
- **`MisterAuditService`**: hash chain SHA-256 canónico, `verifyChain`, evento por operación, transacción con documento. **BE.3 hecho.** `canonical_json.dart` + `hashing.dart` + `MisterAuditService` (`append` dentro de `db.tx`, `verifyChain`, consultas); tamper/huecos detectados y append-only verificado.
- **API Mister**: `GET/POST` solicitudes, OT, asignaciones, recepción, `GET timeline`, `GET /api/audit/verify`. **BE.4 hecho.** Rutas en `lib/server/routes.dart`, montadas bajo `/api`; validación estricta (milésimas `int`), idempotencia por id, auditoría atómica por operación y bloqueo de cambios sobre `CERRADA`.
- **Cliente Almacén** `AlmacenClient` (token supervisor propio, renovación, reintento 401): `stock`, `movements`, `brigades`, `dashboard`, health. **Solo lectura. T1.3**
- **Inventario** espejo read-only + cache local + sync; **conciliación** `conciliar(solicitud, inventario) → completo|parcial|sin_stock`. **INV.1–INV.4**
- **Brigadas** `BrigadaRepository`: store propio + sync `/api/brigades`. **BR.1–BR.3**
- **Offline capaz**: cache inventario/brigadas + **outbox FIFO** para recepciones/solicitudes, idempotente por `kind+id`, hash conservado, reintentos y sync al reconectar. **PL.2 completa en UI**: al fallar la red la recepción/solicitud se guarda, la pestaña OT muestra el contador pendiente, se reintenta al refrescar/arrancar y `Reintentar ahora` reenvía en FIFO. El cierre de OT no se encola: depende de una recepción ya confirmada.

Detalle, tareas y criterios de aceptación: **[docs/PLAN_MISTER.md](docs/PLAN_MISTER.md)**.

### Backend propio — BE.1/BE.2/BE.3/BE.4 (base + dominio + auditoría + API)

Supuesto **(A)** del plan: servidor embebido `shelf` + SQLite WAL. La confirmación senior de §5.1 sigue
abierta; el contrato/canal de `AsignacionEstado` (§5.2) también.

- `lib/server/db.dart`: `MisterDatabase.open(path, {migrations})` aplica `PRAGMA foreign_keys=ON`,
  `journal_mode=WAL`, `synchronous=NORMAL` y `busy_timeout=5000`; usa `BEGIN IMMEDIATE` en `tx()`
  (commit/rollback, sin anidar). Versiona con `PRAGMA user_version` y aplica **migraciones pendientes**:
  `001` fuera de transacción (lleva PRAGMAs) y `002` dentro de `BEGIN IMMEDIATE`; si `002` falla, hay
  rollback y `user_version` no avanza. Reabrir una base v1 la actualiza a v2 conservando los datos.
- `lib/server/mister_server.dart`: `MisterServer` con `shelf_router`; `GET /health` (alias `/api/health`)
  informa `ok`, versión, `schemaVersion` y el estado de WAL/FK/timeout. Errores en JSON español, sin stack.
- `assets/sql/001_mister_schema.sql`: infraestructura (`settings`).
- `assets/sql/002_mister_domain.sql`: dominio de §4 — `brigada`, `solicitud_material`, `solicitud_item`,
  `orden_trabajo`, `ot_item`, `asignacion`, `conciliacion`, `recepcion`, `audit_events`, `cierre` — con
  cantidades `*_milli` enteras, fechas ISO-8601 UTC, FK `ON DELETE RESTRICT` y CHECKs de estados
  (`completo|parcial|sin_stock`, `CERRADA|PARCIAL`, `mister|almacen`, etc.).
- **Triggers (BE.2):** `audit_events`, `recepcion` y `cierre` son append-only (`APPEND_ONLY` en UPDATE/DELETE);
  una OT `CERRADA` no se actualiza ni se borra (`ORDEN_CERRADA`) y sus `ot_item` quedan bloqueados; los
  `hash` de OT y solicitud son inmutables (`HASH_INMUTABLE`). Sin `ON DELETE CASCADE`.
- **Auditoría (BE.3):** `hash = SHA-256(prevHash \n seq \n occurredAt \n actorId \n action \n
  entityType \n entityId \n payloadCanónico)`; génesis = 64 ceros; `seq` monotónico. `append(...)` exige
  estar dentro de `db.tx(...)` (si no, `StateError`) para que el evento y la mutación sean atómicos.
  `verifyChain()` recomputa cada hash y detecta tamper, `prev_hash` roto, huecos y reordenamiento;
  las consultas `list`/`forEntity`/`latestForEntity` son de solo lectura. `actor_name` y `correlation_id`
  no forman parte del hash.
- **API (BE.4):** montada en `lib/server/routes.dart` bajo `/api`:
  - `GET/POST /api/solicitudes`, `GET /api/solicitudes/:id`
  - `GET/POST /api/ot`, `GET /api/ot/:id`, `GET /api/ot/:id/timeline`
  - `GET/POST /api/asignaciones`, `GET /api/asignaciones/:id`, `POST /api/asignaciones/estado`
  - `POST /api/recepcion`, `GET /api/recepcion`, `GET /api/recepcion/:id`
  - `POST /api/cierre`, `GET /api/cierre`, `GET /api/cierre/:id`
  - `GET /api/audit`, `GET /api/audit/verify`
  - Errores `{code, message}` en español; `POST` idempotente por id; sin borrado; una OT `CERRADA`
    devuelve `409 ORDEN_CERRADA`. Actor por `x-mister-actor`/`x-mister-actor-name` (o `actorId` del body);
    correlación opcional por `x-correlation-id`. Cada mutación inserta su evento de auditoría en la misma
    transacción. `POST /api/recepcion` actualiza `recibida_milli` de la OT (sin tocar inventario de Almacén).
    `POST /api/asignaciones` refleja la asignación acumulada en `ot_item.asignada_milli` y pasa la OT a
    `asignacion_enviada` (sin reducir lo ya asignado).
- `bin/mister_server.dart`: entrypoint aparte (supuesto B). No hay secretos; configuración por argumentos
  o entorno (`MISTER_PORT`, `MISTER_DB`):

```bash
dart run bin/mister_server.dart --port 8788 --db .mister/mister.db
```

La base por defecto vive en `~/.mister/mister.db`. La app Flutter no arranca el servidor todavía;
el build web no importa `lib/server/` (SQLite es nativo). No se abre ni modifica la base de Almacén.

## Modelo de dominio (resumen)

Backend propio de Mister (plan §4). Cantidades en **milésimas** enteras; nunca `double`.

**DOM.1:** los modelos de §4 están implementados en `lib/models/` como clases inmutables
(`fromJson`/`toJson`, `copyWith`, `==`/`hashCode`), con enums de estado y parsing tolerante
(camelCase/snake_case, fechas a UTC, cantidades `int` no negativas). `SolicitudItem` se comparte
con `conciliar()` (reexportado desde `lib/core/conciliacion.dart`). `pendienteMilli` es derivado en
`OtItem`/`AsignacionItem`/`RecepcionItem`. `Cierre` y `AsignacionEstado` documentan que §5.2/CL.2
siguen pendientes de confirmación.

| Entidad | Campos clave |
|---|---|
| `Brigada` | `id`, `nombre`, `responsable`, `contacto`, `activa`, `almacenId?`, `notas` (sync con Almacén) |
| `SolicitudMaterial` | `id`, `brigadaId`, `origen(archivo\|qr\|manual\|api)`, `estado`, `items[]`, `creadaEn`, `hash`, `archivoOrigen?` |
| `SolicitudItem` | `sku`, `nombre`, `unidad`, `cantidadMilli`, `notas` |
| `OrdenTrabajo` (OT Mister) | `id`, `folio`, `brigadaId`, `solicitudId?`, `descripcion`, `scheduledFor`, `estado`, `items[]`, `creadaEn`, `hash` |
| `OtItem` | `sku`, `nombre`, `unidad`, `cantidadMilli`, **`asignadaMilli`**, **`recibidaMilli`**, `pendienteMilli` |
| `Asignacion` | `id`, `ordenId`, `brigadaId`, `estado`, `items[]`, `almacenRef?`, `actualizadaEn` (+ `AsignacionEstado` de Almacén) |
| `Conciliacion` | `ordenId`, `itemSku`, `solicitadoMilli`, `disponibleMilli`, `asignadoMilli`, `pendienteMilli`, `resultado(completo\|parcial\|sin_stock)` |
| `Recepcion` | `id`, `ordenId`, `brigadaId`, `recibidoPor`, `recibidoEn`, `items[]`, `hash` (append-only + hash) |
| `AuditEvent` | `seq`, `occurredAt`, `actor`, `action`, `entityType`, `entityId`, `payload`, `prevHash`, `hash` (append-only + hash chain) |
| `InventarioItem` | `productId`, `sku`, `nombre`, `unidad`, `stockMilli`, `reservadoMilli`, `disponibleMilli`, `minStockMilli`, `syncEn` (espejo read-only de Almacén) |

### Estados de la OT (Mister)

```
solicitud_recibida → conciliada → orden_creada → asignacion_enviada → asignacion_recibida → recibida → CERRADA (inmutable)
                                                                                 ↑ resto pendiente: PARCIAL
```

- **Cierre** al registrar `Recepcion` completa de la brigada (o acordar cierre parcial explícito). Resto pendiente ⇒ `PARCIAL`.
- Una vez `CERRADA`, no se edita; corrección = **nuevo evento/nota**, nunca mutación. `Recepcion` y `Cierre` append-only + hash.

### Cierre inmutable (append-only + SHA-256)

- `audit_events`, `recepcion`, `cierre`: **append-only**, sin editar/borrar (triggers; inmutabilidad `CERRADA`).
- **Hash chain SHA-256** canónico (como `audit_events` de Almacén). `GENESIS` = 64 ceros.
- `hash = SHA-256(prev + "\n" + seq + "\n" + occurred + "\n" + actor + "\n" + action + "\n" + entityType + "\n" + entityId + "\n" + payloadCanonico)`.
- Verificación: `GET /api/audit/verify` (Mister); referencia Almacén `POST /api/audit/verify`. Timeline de OT + verificación de cadena. **CL.2/CL.3**

## Contrato con Almacén

Contexto hermano: `E:\samir\Almacen` (`docs/API.md`, `ARQUITECTURA.md`, `FLUJOS.md`, `TRAZABILIDAD.md`, `SEGURIDAD.md`).

- **Base:** `http://<ip-del-almacen>:8787` (LAN); ejemplo en login `http://192.168.1.10:8787`.
- **Auth:** `POST /api/auth/login` → token **bearer 12 h**; renueva token; `POST /api/auth/logout`; `GET /api/me`.
  Mister se autentica con **usuario propio `supervisor`**. `POST /api/auth/login` **no** requiere auth previa.
- **Rol supervisor:** roles Almacén `admin/supervisor/operador`. Con `supervisor`, Mister puede:
  `POST /api/brigades`, `POST /api/third-parties`, `POST /api/audit/verify`; leer todo; `GET /api/dashboard`.
  (`PUT /api/brigades/:id`, `PUT /api/third-parties/:id`, `POST /api/inventory/entries|adjustments` **no se usan** (Mister **no** escribe inventario). **OT:** Mister **crea OT propias** (origen Mister) **y** lee/ingiere OT **originadas en Almacén** vía `/api/work-orders*` + `/api/dispatches*`.)
- **Endpoints usados hoy (código):**
  - `POST /api/auth/login` — body `{ username, password, deviceName: "Mister mobile" }`; respuesta `token`.
  - `GET /api/dashboard` — `workOrdersByStatus`, `dispatchesToday`, `stockAlerts`, ...
- **Endpoints reutilizables (contrato Almacén, solo lectura + sync brigadas):**
  - Inventario read-only: `GET /api/inventory/stock?query=`, `GET /api/inventory/movements?productId=&from=&to=&limit=`.
  - Brigadas: `GET /api/brigades`; `POST /api/brigades` / `PUT /api/brigades/:id` (sync; crear/editar no es inventario).
  - Terceros: `GET /api/third-parties`; `POST /api/third-parties`.
  - `GET /api/dashboard`; `GET /api/me`; `POST /api/auth/logout`.
  - Inmutabilidad/hash chain Almacén (referencia): `audit_events`, `POST /api/audit/verify`, `GET /api/verify?code=`, `GET /api/verify/<código>`.
  - `GET /api/health`.
- **Inventario read-only:** `InventarioItem` espejo; **disponible = stock − reservas**; Mister **nunca** escribe stock en Almacén;
  **reserva parcial propia de Mister** + resto pendiente. **OT origen Mister o Almacén; estado de asignación originado por ambos.**
- **Gap hoy en Almacén:** canal/esquema explícito para `AsignacionEstado` (§3.3); sync OT Almacén↔Mister; canal Mister↔brigada por red (hoy Mi Brigada offline/archivo).

### `AsignacionEstado` (originado por Mister y Almacén, propuesto §3.3)

```json
{ "origen": "mister|almacen", "ordenId": "...", "ordenOrigen": "mister|almacen", "asignacionId": "...", "estado": "...", "items": [], "actualizadoEn": "ISO-8601" }
```

`estado ∈ { pendiente, reservada, en_preparacion, asignada, enviada, no_disponible }`. **Esquema/canal a confirmar.**

## Contratos de archivo/QR brigada ↔ Mister

Formato offline estilo `.mibrigada`. JSON v1. **CT.1 hecho:** los schemas están en `docs/schemas/`
(`mister.solicitud.schema.json`, `mister.recepcion.schema.json`, `AsignacionEstado.schema.json`) con
ejemplos válidos e inválidos en `docs/schemas/examples/`; `test/contracts/schemas_test.dart` valida con un
validador JSON-Schema mínimo sin dependencias nuevas y prueba el round-trip con los modelos DOM.1.

### `mister.solicitud` v1 (brigada → Mister, solicitud de materiales)

```json
{
  "format": "mister.solicitud", "version": 1,
  "solicitudId": "...", "brigadaId": "...", "generadoEn": "ISO-8601",
  "items": [{ "sku": "CEM-42", "nombre": "...", "unidad": "SACO", "cantidadMilli": 48000 }],
  "notas": ""
}
```

### `mister.recepcion` v1 (brigada → Mister, notificación de recepción)

```json
{
  "format": "mister.recepcion", "version": 1,
  "ordenId": "...", "solicitudId": "...", "brigadaId": "...",
  "recibidoPor": "...", "recibidoEn": "ISO-8601",
  "items": [{ "sku": "CEM-42", "cantidadMilli": 48000, "recibidoMilli": 48000 }]
}
```

Recepción por **archivo / QR / manual**; evidencia original + SHA-256; `recibidoMilli ≤ cantidadMilli` y cantidades enteras. Recepción completa (o cierre parcial explícito) ⇒ `CERRADA`/`PARCIAL` inmutable. **CL.1/CL.2 hechos** (parser estricto + `POST/GET /api/cierre`); **SO.2** importa/valida/envía y **CL.3** muestra el timeline con badge de cadena.

## Plataformas

**Todas**, un solo proyecto: **Android, iOS, Windows, macOS, Linux, web**. Carpetas generadas:
`android/`, `ios/`, `windows/`, `macos/`, `linux/`, `web/`. Un `main.dart` + `AppShell` responsive
(`NavigationBar` en móvil, `NavigationRail` ≥ 900 px en escritorio). Permisos base: Android `INTERNET` +
`ACCESS_NETWORK_STATE` + cleartext LAN `:8787`; iOS ATS `NSAllowsLocalNetworking` + descripción de red local;
macOS `network.client`. Cámara QR nativa pendiente (**PL.1**); offline con **outbox** integrada en la UI (**PL.2**).
Build web verificado (`flutter build web --release`).

## Requisitos

- **Flutter `3.50.1`** (canal stable) — verificado `flutter --version`.
- **Dart `3.14.0`**; `pubspec.yaml`: `environment.sdk: ^3.14.0`.
- Dependencias: `material_ui ^1.1.0`, `http ^1.6.0`, `shared_preferences ^2.5.6`, `provider ^6.1.5+1`,
  `cupertino_icons ^1.0.8`, y backend propio **BE.1**: `shelf ^1.4.3`, `shelf_router ^1.1.5`, `sqlite3 ^2.9.4`,
  `sqlite3_flutter_libs ^0.5.42`, `path ^1.9.1`, `path_provider ^2.1.6`, `crypto ^3.0.8`, `uuid ^4.6.0`.
  Dev: `flutter_test`, `flutter_lints ^6.0.0`. Lints: `package:flutter_lints/flutter.yaml`.
- Por plataforma: Android (SDK/emulador), iOS/macOS (**macOS + Xcode**), Windows (**Windows + Visual Studio/C++**),
  Linux (**toolchain clang/ninja/gtk**), web (**Chrome** para `-d chrome`; `-d web-server` sin Chrome).

## Cómo correr

```bash
flutter pub get
flutter devices            # lista dispositivos conectados
flutter run -d <deviceId>  # arranca en el dispositivo elegido
```

**Por plataforma** (`flutter run`, dispositivo vía `-d`):

| Plataforma | Comando |
|---|---|
| Android | `flutter run -d android` (dispositivo/emulador) |
| iOS | `flutter run -d ios` (macOS + Xcode; simulador `-d <id>`) |
| Windows | `flutter run -d windows` |
| macOS | `flutter run -d macos` |
| Linux | `flutter run -d linux` |
| Web | `flutter run -d chrome` (o `-d web-server`) |

Login en la app (`LoginScreen`): **Servidor** (URL base Almacén, p. ej. `http://192.168.1.10:8787`, sin `/` final),
**Usuario**, **Clave**. Credenciales/token persistidas en `SharedPreferences`. Builds:
`flutter build apk|appbundle|ios|web|windows|macos|linux`.

**Servidor Mister (BE.1/BE.2/BE.4)**, aparte de la app:

```bash
dart run bin/mister_server.dart --port 8788 --db .mister/mister.db
curl http://127.0.0.1:8788/health
curl http://127.0.0.1:8788/api/audit/verify
curl -X POST http://127.0.0.1:8788/api/solicitudes \
  -H "content-type: application/json" -H "x-mister-actor: supervisor" \
  -d '{"solicitudId":"SOL-1","brigadaId":"BRG-01","items":[{"sku":"CEM-42","cantidadMilli":48000}]}'
```

## Analizar y testear

```bash
flutter analyze   # lints + analizador estático (objetivo: 0 issues)
flutter test      # suite: core/, contracts, models, repositories, screens + smoke de la app
dart format .     # formateo
```

Regla de oro heredada: **`flutter analyze` + `flutter test` verdes por tarea**; `flutter test` **pasa**.
CI: `.github/workflows/ci.yml` ejecuta `dart format --set-exit-if-changed`, `flutter analyze` y `flutter test`
en cada push/PR (K.4).
Build: `.github/workflows/build.yml` compila las 6 plataformas en cada push a `main` y, al empujar un tag
`v*`, publica un **GitHub Release** con el APK debug y los zips de iOS/Windows/macOS/Linux/web:

```bash
git tag v1.0.1
git push origin v1.0.1
```

Estado actual: `flutter analyze` → **0 issues**; `flutter test` → **386 tests verdes**; `dart format` limpio.
Completado del MVP: **T0.1/T0.2/T0.3**, **T1.1/T1.2/T1.3** (read-only), **INV.1/INV.2/INV.3/INV.4**,
**BR.1/BR.2/BR.3**, shell responsive y permisos base (**PL.1 parcial**), **BE.1** (servidor `shelf` +
SQLite WAL, `/health`, entrypoint), **BE.2** (tablas de dominio, migración v1→v2 y triggers
append-only/`CERRADA`), **DOM.1** (modelos inmutables de §4 con JSON, enums y milésimas `int`),
**BE.3** (hash chain SHA-256 canónico, `verifyChain`, append atómico), **CT.1** (JSON Schemas
`mister.*` + `AsignacionEstado`, ejemplos y tests de contrato), **BE.4** (API `/api` con solicitudes,
OT, asignaciones, recepción, cierre, timeline y verificación de auditoría), **SO.1/SO.2** (parser +
repositorio idempotente + pantalla de importación/validación/envío), **OT.1/OT.1b/OT.2/OT.3**
(crear/ingerir/asignar con reserva parcial y unificar `AsignacionEstado`), **CL.1/CL.2/CL.3**
(recepción, cierre inmutable y timeline con verificación), **UI de OT** (pestaña OT, lista, detalle con
asignación/recepción/cierre e historial, y alta de solicitud→OT) y **PL.2** (outbox FIFO persistente
idempotente con reintentos + encolado automático sin red, contador en la pestaña OT y reenvío manual/al
refrescar).
Pendiente: cámara QR nativa (**PL.1**, requiere dependencia), builds firmados de tienda (requieren
keystore/certificados), golden snapshots (**K.3**, requieren decisión de renderer) y revisiones senior
§5.1/§5.2/§5.4. Ver `docs/PENDIENTES_APROBACION.md`.

## Documentación

- **[docs/PLAN_MISTER.md](docs/PLAN_MISTER.md)** — plan completo propuesto por el senior: rol/arquitectura,
  revisión del existente, contrato con Almacén (§3), modelo de dominio + estados OT + cierre inmutable (§4),
  preguntas abiertas (§5), tareas T0/T1/INV/BR/BE/SO/OT/CL/PL/K (§6), MVP (§7), reglas de oro (§8).
- Contexto hermano Almacén: `E:\samir\Almacen\docs\API.md`, `ARQUITECTURA.md`, `FLUJOS.md`, `MODELO_DATOS.md`,
  `PAQUETE_MI_BRIGADA.md`, `SEGURIDAD.md`, `TRAZABILIDAD.md`.
