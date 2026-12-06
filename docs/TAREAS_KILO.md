# Tareas para kilo code — Mister

> Generado a partir de `docs/PLAN_MISTER.md` (§1–§8). Backlog **ordenado** de tareas asignables a **kilo code (programador junior)**. **No se modifica código en este paso**; cada tarea se implementa después en un PR pequeño.
> **Repo:** `E:\samir\Mister` (Flutter 3.50.1 / Dart 3.14.0; paquete `mister` 1.0.1+2). **No tocar `E:\samir\Almacen`**; se usa solo como referencia **read-only**.
> Fuente de verdad: `docs/PLAN_MISTER.md`. Si una tarea contradice el plan, prevalece el plan; ante duda, senior. Cada tarea declara **id, título, contexto, archivos a tocar, pasos, criterio de aceptación, dependencias y marca**.

## Leyenda de marcas

- **[∥] paralelizable**: independiente; no depende de tareas en curso; se puede repartir a subagentes distintos en paralelo (siempre que sus dependencias `[→]` estén verdes).
- **[→] dependiente**: requiere las tareas de **Dependencias** terminadas y con `flutter analyze` + `flutter test` verdes antes de empezar. (Una tarea sin dependencias y marcada `[∥]` puede arrancar de inmediato.)
- **[S] senior revisa**: junior implementa, senior aprueba antes de mergear; o tarea reservada a senior.

## Reglas para kilo code (todas las tareas)

1. **Criterio global:** `flutter analyze` → **0 issues**; `flutter test` → **verde**; `dart format .`. Comando de verificación: `flutter analyze && flutter test`. No romper tests existentes; añadir los tests indicados.
2. **Sin tocar lo ajeno:** modificar solo los **archivos a tocar**; crear solo los nuevos indicados; nada fuera; no tocar `E:\samir\Almacen`; no borrar ni reescribir lo que no sea de la tarea.
3. **Idioma UI español**; mensajes de error claros en español.
4. **Cantidades enteras en milésimas** (`...Milli`), tipo `int`, **nunca `double`**; dinero enteros en centavos.
5. **Inmutabilidad:** append-only + hash chain SHA-256; no se edita/borra; corrección = **nuevo evento/nota**, nunca mutación.
6. **Mister no es autoridad de inventario:** Almacén lo es; inventario read-only. **OT puede originarse en Mister o en Almacén;** Mister la normaliza; **estado de asignación originado por ambos;** reserva parcial propia.
7. No hardcodear secretos (credencial `supervisor`, tokens); el almacenamiento de secretos lo define senior.
8. No añadir dependencias salvo que la tarea lo indique; si se necesita, pedir revisión senior.

## Reglas de oro heredadas (§8 plan) — no romper

- Inmutabilidad append-only + hash; no se borra; correcciones = nuevo evento.
- Mister **no es autoridad de inventario**; Almacén lo es; inventario read-only.
- OT puede originarse en Mister o en Almacén; Mister normaliza. Estado de asignación originado por ambos. Reserva parcial propia.
- Cantidades enteras en **milésimas**; dinero enteros en centavos; nunca `double`.
- `flutter analyze` + `flutter test` verdes por tarea.

## Preguntas abiertas del plan (§5) que condicionan tareas

1. **Backend propio (A/B/C).** Supuesto **(A)** embebido `shelf` + SQLite. Senior confirma antes de **BE.1**; **(B)** servicio aparte cambia solo el entrypoint. No bloquea T0/T1.
2. **Contrato `AsignacionEstado` (Almacén→Mister).** Hoy no existe; propuesto §3.3. Senior confirma campos y canal (API/webhook/polling/archivo) antes de cerrar **OT.3**; **CT.1** deja el schema propuesto. No bloquea T0/T1.
3. **Reserva parcial.** Supuesto: **propia de Mister** (no se reserva stock en Almacén; inventario read-only; `disponible = stock − reservas`). Senior confirma.
4. **Credencial de brigada** para notificar recepción. Archivo/QR no necesita cuenta; vía red requiere senior. Afecta **CL.1** / **PL.2**.
5. **Sync de brigadas.** Supuesto: leer `/api/brigades` + copia local; escritura hacia Almacén solo si senior confirma. Afecta **BR.2**.

## Orden y paralelismo

Ejecutar en orden; los `[∥]` se reparten en paralelo cuando sus `[→]` estén verdes. Bloques:
**T0 → T1 → INVENTARIO + BRIGADAS → BACKEND PROPIO (BE) → SOLICITUDES/OT/ASIGNACIÓN/CIERRE → PLATAFORMAS → CALIDAD/TESTS.**
MVP (§7 plan) = **T0 + T1 + INVENTARIO + BRIGADAS** (+ base preparada para BE/SO/OT/CL; no necesariamente completos en MVP).

---

## Bloque T0 — higiene base [∥]

### T0.1 — Migrar `material` → `material_ui` [∥]
- **id:** T0.1 · **marca:** [∥]
- **título:** Migrar `package:flutter/material.dart` → `package:material_ui/material_ui.dart`.
- **contexto:** Baseline `flutter analyze` sale **código 1** por 3 `info`: import `package:flutter/material.dart` **deprecado**. Paquete `material_ui ^1.1.0` ya está en `pubspec.yaml`. **No cambiar lógica.**
- **archivos a tocar:** `lib/main.dart`, `lib/screens/login_screen.dart`, `lib/screens/dashboard_screen.dart`. (Solo la línea de `import`; ajustar referencias si `material_ui` no re-exporta algún símbolo, sin cambiar comportamiento.)
- **pasos:**
  1. En los 3 archivos, reemplazar `import 'package:flutter/material.dart';` por `import 'package:material_ui/material_ui.dart';`.
  2. `flutter analyze`; corregir referencias rotas mínimas (p. ej. `Colors`, `ThemeData`, `Icons`, `Scaffold`, `FilledButton`, `CircularProgressIndicator`) sin alterar lógica.
  3. `flutter test`.
- **criterio de aceptación:** `flutter analyze` **0 issues** (hoy 3 `info`); `flutter test` verde; diff limitado a imports/símbolos de material; sin cambios de lógica.
- **dependencias:** ninguna.

### T0.2 — README real de Mister [∥]
- **id:** T0.2 · **marca:** [∥]
- **título:** README real de Mister (rol, arquitectura, run/build, contrato con Almacén, entrypoints).
- **contexto:** `README.md` no cumple el objetivo (en el commit base es plantilla Flutter; el working tree puede traer un borrador; **verificar estado real antes de reescribir, no pisar trabajo ajeno**). Mister = **"el Tercero"** + capa entre brigada y almacén; backend propio; **OT origen Mister o Almacén**; estado de asignación originado por ambos; conciliación inventario read-only; reserva parcial propia; cierre inmutable (§1–§1.1 plan). No se toca código.
- **archivos a tocar:** `README.md` (reescribir contenido; sin tocar código).
- **pasos:**
  1. **Rol:** diagrama brigada→Mister→asignación; concilia con Almacén inventario read-only; recibe `AsignacionEstado`; cierre inmutable append-only + SHA-256.
  2. **Arquitectura:** app Flutter (todas las plataformas, un solo `main.dart`) + **servidor embebido propio `shelf` + SQLite WAL** (esquema `mister`; BE.1) + cliente HTTP de Almacén (`AlmacenClient`, T1.3); Mister autentica en Almacén como `supervisor` propio; no escribe inventario en Almacén.
  3. **Run/build:** `flutter pub get`, `flutter run -d <android|ios|windows|macos|linux|chrome>`, `flutter build <plataforma>`, `flutter analyze`, `flutter test`, `dart format .`; servidor embebido + entrypoint aparte (B) indicado.
  4. **Contrato con Almacén** (§3 plan): reutilizado (`/api/auth/*`, `/api/me`, `/api/dashboard`, `GET /api/inventory/stock`, `GET /api/inventory/movements`, `/api/brigades`, audit/verify; inventario read-only; LAN `:8787`; bearer 12 h) + **nuevo** `mister.solicitud` v1, `mister.recepcion` v1, `AsignacionEstado` (§3.3); ver `docs/schemas/` (CT.1); pendientes §5 marcados.
  5. **Entrypoints:** `lib/main.dart` (`MisterApp`, `AppState`, `Root`); servidor embebido `lib/server/mister_server.dart` (BE.1); `bin/mister_server.dart` opcional.
  6. **Idioma** español UI; **cantidades en milésimas int**; reglas de oro §8.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes (no se toca código); README sin plantilla; secciones anteriores presentes; pendientes §5 marcados como "a confirmar".
- **dependencias:** ninguna (contenido de BE/CT se afina tras esas tareas; dejar `TODO senior`).

### T0.3 — `analysis_options` + `dart format` [∥]
- **id:** T0.3 · **marca:** [∥]
- **título:** Revisar `analysis_options.yaml`, `dart format`, (CI opcional).
- **contexto:** `analysis_options.yaml` incluye `package:flutter_lints/flutter.yaml`, excluye carpetas de plataformas y `build/`, sin reglas extra. Plan T0.3.
- **archivos a tocar:** `analysis_options.yaml`; todo el repo vía `dart format`. (CI **opcional** se hace en **K.4**; no duplicar.)
- **pasos:**
  1. Revisar lints; mantener `flutter_lints`; activar solo reglas seguras que no generen avalancha (p. ej. `prefer_single_quotes`, `always_use_package_imports` si se decide con senior); no desactivar reglas para silenciar errores.
  2. `dart format .` (o `dart format --set-exit-if-changed .` en CI).
  3. `flutter analyze && flutter test`.
- **criterio de aceptación:** `flutter analyze` 0 issues; `flutter test` verde; `dart format --set-exit-if-changed .` verde tras formatear; sin silenciar lints.
- **dependencias:** puede ir tras **T0.1** para no reformatear dos veces; no bloquea T1. (Marcada `[∥]` según plan.)

---

## Bloque T1 — núcleo HTTP/estado [∥ tras T0.1]

### T1.1 — `ApiService` robusto [→T0.1]
- **id:** T1.1 · **marca:** [→]
- **título:** `ApiService` robusto + `ApiException` tipada.
- **contexto:** `lib/core/api_service.dart` (40 líneas) tiene `get/post/put`, bearer, JSON; **sin** `delete`, timeout, errores tipados, renovación; `clear()` no borra `base_url`; `_u` no normaliza URL; `save()` persiste nulls; `clear()` solo borra `token`. Plan T1.1.
- **archivos a tocar:** `lib/core/api_service.dart`; **nuevo** `lib/core/api_exception.dart`; **nuevo** `test/core/api_service_test.dart`; ajuste mínimo de llamadas en `lib/main.dart` y `lib/screens/dashboard_screen.dart` (T1.2 los limpia); `pubspec.yaml` **no** requiere dep nueva (`http`; tests con `package:http/testing.dart` `MockClient`).
- **pasos:**
  1. **`ApiException`**: `statusCode`, `code`, `message`, `body`, `uri`; `toString` claro; `fromResponse` parseando error JSON `{code,message}` si existe; `statusCode == 0` para timeout/red.
  2. **`get/post/put/delete`**; `Uri` correcto; **normalizar `baseUrl`**: `trim`, quitar `/` final, unir con `/`, `queryParameters`, no concatenar a ciegas; (`_u`).
  3. **`timeout`** (default p. ej. 15 s; `.timeout`; onTimeout → `ApiException(statusCode: 0, code: 'timeout', message: ...español...)`).
  4. **Headers**: `Content-Type: application/json`, `Accept: application/json`, `Authorization: Bearer <token>` si hay token; **no enviar body null**; `jsonEncode`.
  5. **Respuestas no-2xx → lanzar `ApiException`**; ofrecer `sendRaw`/`requestRaw` para quien necesite el `http.Response` crudo; no tragar errores.
  6. **`postLogout`**: `POST /api/auth/logout` best-effort (no romper si falla); **`clear()` limpia `base_url` + `token`** en memoria y en `SharedPreferences`; `save()` **no persistir nulls** (`remove`); no guardar strings vacíos.
  7. Actualizar `AppState.login` (`lib/main.dart`) y `DashboardScreen._load` (`lib/screens/dashboard_screen.dart`) con `try/catch` mínimo; sin reescribir aún (eso es T1.2).
- **tests:** URL join + trailing slash; normalización baseUrl; headers bearer; body null; `delete`; timeout; `ApiException` en no-2xx + parseo `code/message`; `clear()` borra `base_url`+`token`; `save()` no persiste nulls; `postLogout`. Cliente **fake** (`MockClient`); sin red real.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; tests anteriores en `test/`; sin `double`; sin cambios fuera de lo listado.
- **dependencias:** **T0.1**. (Bloque T1 `[∥ tras T0.1]`.)

### T1.2 — Auth/sesión Mister [→T1.1]
- **id:** T1.2 · **marca:** [→]
- **título:** Login, logout, restaurar sesión, expirar token, `GET /api/me`, rol; `AppState` limpio.
- **contexto:** Hoy `AppState` (`lib/main.dart`) hace login inline contra `/api/auth/login`, guarda `token`/`base_url`, `logout` llama `clear()`, sin `/api/auth/logout`, sin `GET /api/me`, sin rol, sin expiración. Plan T1.2. Contrato §3.1: `POST /api/auth/login`, `POST /api/auth/logout`, `GET /api/me`, roles `admin/supervisor/operador`, bearer 12 h. **Autenticación Mister** (app↔servidor Mister) es distinta de la **credencial `supervisor` de Mister→Almacén** (T1.3).
- **archivos a tocar:** **nuevo** `lib/core/auth_service.dart`; **nuevo** `lib/core/app_state.dart` (sacar `AppState` de `lib/main.dart`; `lib/main.dart` slim + importa; `login_screen.dart`/`dashboard_screen.dart` actualizan import); `lib/core/api_service.dart` (uso); **nuevo** `test/core/auth_service_test.dart`, `test/core/app_state_test.dart`. (Marca `[S]` para senior revisa antes de mergear.)
- **pasos:**
  1. `AuthService` (usa `ApiService`): `login(url,user,pass,deviceName)`; `logout` (`postLogout` + limpiar); `restoreSession` (recargar `base_url`+`token`; verificar con `GET /api/me`; si 401/expired limpiar); `me()`; `role`; `isAuthed`; expiración de token (401 → `expire()` limpiar + notificar).
  2. Persistir `base_url` + `token` en `SharedPreferences` (sin nulls); no persistir clave/password.
  3. `AppState extends ChangeNotifier` **limpio**: `ready`, `authed`, `role`, `user`, `init`, `login`, `logout`, `expire`; `notifyListeners` correcto; sin lógica HTTP suelta en `main.dart`.
  4. Servidor destino: superficie `/api/auth/login|logout` + `GET /api/me`. **Senior confirma** si auth vive en **backend propio Mister (BE.4)** o en **Almacén-compatible** (hoy app usa `baseUrl` Almacén; §5.1). No inventar endpoints.
  5. `Root` sigue: `!ready` → loading; `authed` → Dashboard; else Login.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; tests login ok/fail, logout, restore, expired 401, me/rol; `AppState` sin HTTP inline; sin secretos hardcodeados.
- **dependencias:** **T1.1**. **[S]** senior revisa.
- **nota §5.4:** credencial de brigada para notificar recepción es aparte; no mezclar.

### T1.3 — Capa Almacén `AlmacenClient` (solo lectura) [→T1.1]
- **id:** T1.3 · **marca:** [→]
- **título:** `AlmacenClient` (token `supervisor` propio, renovación, reintento 401); solo lectura.
- **contexto:** Mister opera como cliente HTTP de Almacén además de su backend propio (§1.1). Se autentica como **usuario propio `supervisor`** (`POST /api/auth/login`, bearer; **renueva token**). Inventario **read-only**; no escribe inventario en Almacén. Base Almacén LAN `:8787`. Contrato §3.1/§3.2. Plan T1.3.
- **archivos a tocar:** **nuevo** `lib/core/almacen_client.dart`; **nuevo** `test/core/almacen_client_test.dart`; `pubspec.yaml` no requiere dep nueva. (No mezclar con `ApiService` de sesión Mister; token separado.)
- **pasos:**
  1. Construir sobre `ApiService` (o `http` inyectado; **cliente fake en tests**). Base URL Almacén configurable; no hardcodear host; credenciales `supervisor` **no hardcodeadas** (senior; storage seguro).
  2. `loginSupervisor()` → `POST /api/auth/login`, bearer; **renovación** de token (refresh / re-login); **reintento una vez en 401** tras renovar; serializar renovación (no ráfagas).
  3. **Solo métodos de lectura:** `stock({query})` → `GET /api/inventory/stock?query=`; `movements` → `GET /api/inventory/movements`; `brigades` → `GET /api/brigades`; `dashboard` → `GET /api/dashboard`; `health`; `me`. **Ningún método de escritura** (sin POST/PUT/DELETE a inventario; no crear OT en Almacén; no escribir `/api/brigades` desde aquí).
  4. Errores tipados (`ApiException`, T1.1); timeout; mensajes español; no filtrar token en logs.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; tests auth supervisor, renovación, reintento 401, cada método de lectura, **ausencia de escritura**, base URL; no toca inventario Almacén.
- **dependencias:** **T1.1**. (No depende de T1.2; token separado. Bloque `[∥ tras T0.1]`.)

---

## Bloque INVENTARIO (read-only) [→T1.3]

### INV.1 — Modelo `InventarioItem` + parseo [∥]
- **id:** INV.1 · **marca:** [∥]
- **título:** Modelo `InventarioItem` + `fromJson`/`toJson` tolerante.
- **contexto:** Espejo read-only de Almacén (§4): `productId`, `sku`, `nombre`, `unidad`, `stockMilli`, `reservadoMilli`, `disponibleMilli`, `minStockMilli`, `syncEn`. `lib/models/` vacía. Cantidades **milésimas int**; `disponible = stock − reservas`. Plan INV.1.
- **archivos a tocar:** **nuevo** `lib/models/inventario_item.dart`; **nuevo** `test/models/inventario_item_test.dart`.
- **pasos:**
  1. Clase `InventarioItem` inmutable; campos exactos; `disponibleMilli` (del server o `stockMilli - reservadoMilli`, clamp ≥ 0? definir y testear; documentar elección).
  2. `fromJson` tolerante (claves extra ignoradas; `int` estricto; **no `double`**; `syncEn` ISO-8601 UTC; null-safe); `toJson`; `==`/`hashCode`/`copyWith`.
  3. Aceptar `Map<String,dynamic>`; lanzar `FormatException` clara en español si faltan campos obligatorios o hay tipo inválido.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; round-trip JSON; `int` milésimas; sin `double`.
- **dependencias:** ninguna. `[∥]` (no requiere T1.3 en runtime, aunque el bloque lo indique).

### INV.4 — Conciliación [→INV.1] [S]
- **id:** INV.4 · **marca:** [→] + **[S]**
- **título:** `conciliar(solicitud, inventario) -> resultados` (completo/parcial/sin_stock).
- **contexto:** Conciliación read-only (§1.1/§4): compara `disponible = stock − reservas`; **sin stock suficiente → reservar parcial + resto pendiente**; resultado por item `completo|parcial|sin_stock`. Modelo `Conciliacion` §4. **No reserva stock en Almacén** (supuesto §5.3; reserva propia Mister). Plan INV.4. Lógica pura, testeable; **senior revisa** regla de negocio.
- **archivos a tocar:** **nuevo** `lib/core/conciliacion.dart`; **nuevo** `lib/models/conciliacion.dart`; **nuevo** `test/core/conciliacion_test.dart`.
- **pasos:**
  1. `Conciliacion conciliar(...)`: por item `sku`, `solicitadoMilli`, `disponibleMilli`, `asignadoMilli`, `pendienteMilli`, `resultado`. Agregar `ordenId`, `itemSku`.
  2. `asignadoMilli = min(solicitado, disponible)`; `pendienteMilli = solicitado − asignado`; `resultado`: `completo` (asignado==solicitado), `parcial` (0<asignado<solicitado), `sin_stock` (asignado==0).
  3. `disponibleMilli` por `sku` (case-sensitive? definir; documentar); `sku` ausente en inventario → `sin_stock`, `disponible=0`. SKUs duplicados en inventario → sumar o error (documentar; testear). **No** mutar inventario; **no** llamar red; **no** escribir Almacén.
  4. Entrada `SolicitudItem`/`SolicitudMaterial` (DOM.1) o estructura mínima `{sku, cantidadMilli}`; salida independiente.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; tests completo/parcial/sin_stock; `asignado+pendiente==solicitado`; parcial+pendiente; `disponible=stock−reservado`; ausente; duplicado; **no** reserva inventario; pura.
- **dependencias:** **INV.1** (+ DOM.1 para tipos de solicitud si se usan). **[S]** senior revisa.

### INV.2 — `InventarioRepository` [→INV.1,T1.3]
- **id:** INV.2 · **marca:** [→]
- **título:** Cache local + sync read-only + offline read.
- **contexto:** Cache local (SQLite/prefs; usar `sqlite3` si BE.1, si no `shared_preferences`; **no** tocar Almacén), sync `GET /api/inventory/stock`, `movements`, `syncEn`, lectura offline. Plan INV.2.
- **archivos a tocar:** **nuevo** `lib/repositories/inventario_repository.dart`; **nuevo** `test/repositories/inventario_repository_test.dart`.
- **pasos:**
  1. `syncStock({query})` vía `AlmacenClient.stock` → upsert cache → guardar `syncEn`; `syncMovements`; `watch`/`read` offline; `clear`.
  2. Si red falla → devolver cache + estado `syncEn`/`offline`; no romper; no inventar datos; no escribir inventario.
  3. Cache key por `productId`/`sku`; **no borrar** lo que no llegue salvo `sync full` explícito senior.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; sync ok; offline read; `syncEn`; `movements`; sin escritura inventario; fake client.
- **dependencias:** **INV.1**, **T1.3**.

### INV.3 — Pantalla Inventario [→INV.2]
- **id:** INV.3 · **marca:** [→]
- **título:** Pantalla **Inventario** (lista, búsqueda, filtro, disponible/reservado/min, alertas, pull-to-refresh, estado sync).
- **contexto:** `lib/screens/` no tiene inventario. Read-only. `InventarioItem`. Plan INV.3. Español UI.
- **archivos a tocar:** **nuevo** `lib/screens/inventario_screen.dart`; **nuevo** `test/screens/inventario_screen_test.dart`; `lib/screens/dashboard_screen.dart` (añadir navegación mínima). No tocar inventario de Almacén.
- **pasos:**
  1. Lista de `InventarioItem`; mostrar `nombre`, `sku`, `unidad`, `disponibleMilli`, `reservadoMilli`, `minStockMilli`, `stockMilli` (formato milésimas; no `double`).
  2. Búsqueda por `sku`/`nombre`; filtro (p. ej. solo alertas; `activa`); **alerta stock**: `disponibleMilli < minStockMilli`.
  3. **Pull-to-refresh** → `InventarioRepository.syncStock`; estado sync (`syncEn`, offline, error, loading); estado vacío; mensajes claros español. Responsive básico (PL.1).
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; widget test lista/búsqueda/filtro/alerta/refresh/estados; sin escritura; sin `double`.
- **dependencias:** **INV.2**.

---

## Bloque BRIGADAS [→T1.3]

### BR.1 — Modelo `Brigada` [∥]
- **id:** BR.1 · **marca:** [∥]
- **título:** Modelo `Brigada`.
- **contexto:** Sync con Almacén + store propio (§4): `id`, `nombre`, `responsable`, `contacto`, `activa`, `almacenId?`, `notas`. `lib/models/` vacía. Plan BR.1.
- **archivos a tocar:** **nuevo** `lib/models/brigada.dart`; **nuevo** `test/models/brigada_test.dart`.
- **pasos:** clase inmutable; `fromJson` tolerante (extra ignoradas; null-safe); `toJson`; `copyWith`; `==`/`hashCode`. `activa` default; `almacenId` opcional (id en Almacén); `origen` lo pone repository (no en modelo si no está en §4).
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; round-trip; sin `double`.
- **dependencias:** ninguna. `[∥]`.

### BR.2 — `BrigadaRepository` [→BR.1,T1.3]
- **id:** BR.2 · **marca:** [→]
- **título:** Store propio + sync `/api/brigades`, upsert, marcar origen.
- **contexto:** Brigada store propio de Mister + sync con `/api/brigades` de Almacén (§1.1). `GET/POST/PUT /api/brigades` existe en Almacén, pero Mister no es autoridad de inventario; brigadas sí tienen store propio. §5.5 sync periodicidad a confirmar. Plan BR.2.
- **archivos a tocar:** **nuevo** `lib/repositories/brigada_repository.dart`; **nuevo** `test/repositories/brigada_repository_test.dart`.
- **pasos:**
  1. **Store propio** (SQLite/prefs; tabla `brigada` si BE.1; si no prefs); CRUD local; `activa`.
  2. **Sync** `GET /api/brigades` (`AlmacenClient.brigades`) → **upsert** por `id`/`almacenId`; **marcar origen** (`origen: local|almacen`; `almacenId`); no borrar locales salvo acción explícita.
  3. **No escribir hacia Almacén** por defecto (supuesto §5.5); escritura `POST/PUT /api/brigades` solo si senior confirma. `syncEn`; offline.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; CRUD local; upsert sync; origen; offline; no borra; fake client.
- **dependencias:** **BR.1**, **T1.3**.

### BR.3 — Pantalla Brigadas [→BR.2]
- **id:** BR.3 · **marca:** [→]
- **título:** Pantalla **Brigadas** (lista, detalle, CRUD local, sync, estado).
- **contexto:** UI español; store propio + sync. Plan BR.3.
- **archivos a tocar:** **nuevo** `lib/screens/brigadas_screen.dart`; **nuevo** `test/screens/brigadas_screen_test.dart`; `lib/screens/dashboard_screen.dart` (nav mínima).
- **pasos:**
  1. Lista; búsqueda; `activa`; detalle (`responsable`, `contacto`, `notas`, `almacenId`, origen).
  2. **CRUD local** (alta/editar/desactivar; no borrado destructivo; "sin tocar lo ajeno"); **sync** botón/pull; estado sync/offline/error.
  3. Validación `nombre` requerido; mensajes claros español; responsive básico.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; widget test lista/detalle/CRUD/sync/estados; sin tocar Almacén.
- **dependencias:** **BR.2**.

---

## Bloque BACKEND PROPIO MISTER [→T1.1] (todo **[S]** senior)

> Supuesto **(A)** embebido `shelf` + SQLite WAL; **senior confirma §5.1** antes de **BE.1**. (B) servicio aparte cambia solo el **entrypoint**; el dominio no cambia. **No tocar `E:\samir\Almacen`.** Referencia read-only para patrones: `E:\samir\Almacen\lib\src\server\`, `...\lib\src\core\canonical_json.dart`, `...\lib\src\core\hashing.dart`, `...\lib\src\server\services\audit_service.dart`.
> Dependencias nuevas (pubspec) indicadas por tarea; marcar **[S]**.

### BE.1 — Servidor embebido `shelf` + SQLite WAL [S] [→T1.1]
- **id:** BE.1 · **marca:** [→] + **[S]** (tarea senior; kilo asiste tras confirmar §5.1)
- **estado:** **hecho** (supuesto A; commit `0941cd0`).
- **título:** Servidor embebido `shelf` + SQLite WAL (esquema `mister`), `BEGIN IMMEDIATE`, `PRAGMA foreign_keys`.
- **contexto:** Mister embebe servidor propio + SQLite (mismo patrón Almacén `shelf`+WAL). Esquema `mister`. Plan BE.1 / §1.1. **(B)** solo cambia entrypoint.
- **archivos a tocar:** **nuevo** `lib/server/mister_server.dart`; **nuevo** `lib/server/db.dart`; **nuevo** `lib/server/schema.sql` (o `assets/sql/`); **nuevo** `bin/mister_server.dart` (entrypoint aparte opcional); `lib/main.dart` (arranque embebido opcional); `pubspec.yaml` (+`shelf`, `shelf_router`, `sqlite3`, `sqlite3_flutter_libs`, `path`, `path_provider`, `crypto`, `uuid` como Almacén); **nuevo** `test/server/mister_server_test.dart`.
- **pasos:**
  1. `shelf` + `shelf_router`; `serve` embebido en app + `bin/mister_server.dart`; puerto configurable; health `GET /health`.
  2. SQLite `sqlite3` (+`sqlite3_flutter_libs`); **WAL** `PRAGMA journal_mode=WAL`; **`PRAGMA foreign_keys=ON`**; `PRAGMA busy_timeout`; ruta DB `path_provider`/`path`; esquema `mister`.
  3. **Transacciones `BEGIN IMMEDIATE`**; commit/rollback; FK. No leer/escribir DB Almacén; no tocar inventario Almacén.
  4. Errores JSON español; no exponer stack; no loguear secretos.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; server arranca puerto efímero + temp DB; `/health`; WAL on; FK on; `BEGIN IMMEDIATE`; rollback; sin tocar Almacén.
- **dependencias:** **T1.1**; **§5.1 senior**. **[S]**.

### BE.2 — Esquema + triggers append-only + no borrado + inmutabilidad CERRADA [S] [→BE.1]
- **id:** BE.2 · **marca:** [→] + **[S]**
- **estado:** **hecho** (supuesto A; `assets/sql/002_mister_domain.sql`, migración v1→v2, 13 tests de triggers).
- **título:** Esquema + triggers append-only + no borrado para `audit_events`, `recepcion`, `cierre`; inmutabilidad `CERRADA`.
- **contexto:** §4 + §4.1 + reglas §8. `audit_events` append-only + hash chain; `Recepcion` y `Cierre` append-only + hash; una vez `CERRADA` no se edita; corrección = nuevo evento. Triggers SQLite como Almacén. Plan BE.2.
- **archivos a tocar:** `lib/server/schema.sql` (o `assets/sql/`); `lib/server/db.dart`; **nuevo** `test/server/append_only_test.dart`.
- **pasos:**
  1. Tablas §4: `brigada`, `solicitud_material`, `solicitud_item`, `orden_trabajo`, `ot_item`, `asignacion`, `conciliacion`, `recepcion`, `audit_events`, `cierre`; `AsignacionEstado` ingesta; FK; `ON DELETE RESTRICT`; PKs.
  2. `orden_trabajo.estado` enum §4.1: `solicitud_recibida, conciliada, orden_creada, asignacion_enviada, asignacion_recibida, recibida, CERRADA, PARCIAL`. **Inmutabilidad `CERRADA`.**
  3. **Triggers** `BEFORE UPDATE`/`BEFORE DELETE` `RAISE(ABORT, ...)` en `audit_events`, `recepcion`, `cierre`; bloquear `UPDATE`/`DELETE`; bloquear mutar `orden_trabajo` si `estado='CERRADA'` (salvo insertar evento append-only; no editar campos); `audit_events` solo `INSERT`.
  4. `seq`, `prevHash`, `hash`, `GENESIS` 64 ceros; FK `prevHash` lógica; no permitir reescribir `hash`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; insert ok; **update/delete** en `audit_events`/`recepcion`/`cierre` falla; `CERRADA` no se edita; FK activa; WAL.
- **dependencias:** **BE.1**. **[S]**.

### BE.3 — `MisterAuditService` hash chain SHA-256 canónico [S] [→BE.2]
- **id:** BE.3 · **marca:** [→] + **[S]**
- **estado:** **hecho** (33 tests: `canonical_json`, `hashing`, `mister_audit_service`); **[S] §5.1 pendiente**.
- **título:** `MisterAuditService`: hash chain SHA-256 canónico (como Almacén), `verifyChain`, evento por operación, transacción con documento.
- **contexto:** `AuditEvent` §4. `GENESIS`=64 ceros. `hash=SHA-256(prev+\n+seq+\n+occurred+\n+actor+\n+action+\n+entityType+\n+entityId+\n+payloadCanonico)`. `payloadCanonico` = JSON canónico (claves ordenadas, sin espacios; `DateTime` UTC ISO-8601). Reutilizar patrón Almacén read-only `canonical_json.dart`, `hashing.dart`, `audit_service.dart`. Plan BE.3. `crypto`. **No modificar Almacén.**
- **archivos a tocar:** **nuevo** `lib/core/canonical_json.dart`; **nuevo** `lib/core/hashing.dart`; **nuevo** `lib/server/mister_audit_service.dart`; **nuevo** `test/core/canonical_json_test.dart`, `test/core/hashing_test.dart`, `test/server/mister_audit_service_test.dart`. (Copiar patrón; **no** importar cross-package.)
- **pasos:**
  1. `canonicalJson`/`canonicalize`; mapas claves ordenadas; listas en orden original; `DateTime→UTC ISO`; `jsonEncode` sin espacios; `asJsonMap`.
  2. `sha256Hex`/`sha256Text`/`sha256Json`; `computeAuditHash`; `genesisHash`.
  3. `MisterAuditService.append(...)`: en **misma transacción** que la mutación; `seq` monotónico; `prevHash` del último; `actor`; `action`; `entityType`; `entityId`; `payload` canónico; `occurredAt` UTC ISO; insert `audit_events`. **Evento por operación.**
  4. `verifyChain()`: recorrer `seq`; recomputar `hash`; comparar `prevHash`; detectar huecos/reordenado/tamper; reportar primera discrepancia.
  5. Eventos append-only; nunca `UPDATE`/`DELETE` `audit_events`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; vectores conocidos SHA-256; canónico estable; `verifyChain` verde; **tamper** detectado; reorder/hueco; transacción atómica; append-only.
- **dependencias:** **BE.2**. **[S]**.

### BE.4 — API Mister [→BE.1,BE.2,BE.3]
- **id:** BE.4 · **marca:** [→]
- **estado:** **hecho** (`lib/server/routes.dart`, 17 tests en `test/server/api_test.dart`).
- **título:** API Mister: `GET/POST` solicitudes, OT, asignaciones, recepción, `GET timeline`, `GET /api/audit/verify`.
- **contexto:** Backend propio expone API para brigadas (archivo/QR + recepción) y kilo code (§1.1). Plan BE.4. No crear OT en Almacén; no escribir inventario Almacén.
- **archivos a tocar:** `lib/server/mister_server.dart`; **nuevo** `lib/server/routes.dart`; **nuevo** `test/server/api_test.dart`. (No tocar dominio INV/BR salvo consumo.)
- **pasos:**
  1. `GET/POST /api/solicitudes`; `GET/POST /api/ot`; `GET/POST /api/asignaciones`; `POST /api/recepcion`; `GET /api/ot/:id/timeline`; `GET /api/audit/verify`; health. JSON; `mister.*` schemas CT.1; validación; errores `{code,message}` español.
  2. Cada mutación → `MisterAuditService.append` + transacción + append-only; `POST` idempotente donde aplique (`solicitudId`, `asignacionId`, `ordenId`, `recepcion` id).
  3. No exponer borrado; no permitir editar `CERRADA`; corrección = nuevo evento.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; CRUD-lectura + POST; timeline; verify; append-only; errores; sin borrado; sin escritura Almacén; test server.
- **dependencias:** **BE.1**, **BE.2**, **BE.3**.

---

## Bloque SOLICITUDES + OT + ASIGNACIÓN + CIERRE [→INV,BR,BE]

### DOM.1 — Modelos de dominio Mister (§4) [∥→T0.1]
- **id:** DOM.1 · **marca:** [∥] (tarea extra para kilo; el plan marca SO.1 "[∥ tras modelo]")
- **estado:** **hecho** (`lib/models/*.dart`, 34 tests en `test/models/dominio_test.dart`).
- **título:** Modelos `SolicitudMaterial`, `SolicitudItem`, `OrdenTrabajo`, `OtItem`, `Asignacion`, `Recepcion`, `Cierre`, `AsignacionEstado`.
- **contexto:** §4 plan. `lib/models/` vacía. `InventarioItem`=INV.1; `Brigada`=BR.1; `Conciliacion`=INV.4; `AuditEvent`=BE.3. **Cantidades `int` milésimas; nunca `double`.**
- **archivos a tocar:** **nuevos** `lib/models/solicitud_material.dart`, `lib/models/solicitud_item.dart`, `lib/models/orden_trabajo.dart`, `lib/models/ot_item.dart`, `lib/models/asignacion.dart`, `lib/models/recepcion.dart`, `lib/models/cierre.dart`, `lib/models/asignacion_estado.dart`; **nuevo** `test/models/dominio_test.dart`.
- **pasos:**
  1. Clases inmutables; `fromJson`/`toJson`; `copyWith`; `==`/`hashCode`.
  2. `SolicitudMaterial`: `id`,`brigadaId`,`origen(archivo|qr|manual|api)`,`estado`,`items[]`,`creadaEn`,`hash`,`archivoOrigen?`. `SolicitudItem`: `sku`,`nombre`,`unidad`,`cantidadMilli`,`notas`.
  3. `OrdenTrabajo`: `id`,`folio`,`brigadaId`,`solicitudId?`,`descripcion`,`scheduledFor`,`estado`(§4.1),`items[]`,`creadaEn`,`hash`. `OtItem`: `sku`,`nombre`,`unidad`,`cantidadMilli`,`asignadaMilli`,`recibidaMilli`,`pendienteMilli`.
  4. `Asignacion`: `id`,`ordenId`,`brigadaId`,`estado`,`items[]`,`almacenRef?`,`actualizadaEn`. `AsignacionEstado`: `ordenId?`,`asignacionId`,`estado`,`items[]`,`actualizadoEn`; `estado ∈ {pendiente,reservada,en_preparacion,asignada,enviada,no_disponible}`.
  5. `Recepcion`: `id`,`ordenId`,`brigadaId`,`recibidoPor`,`recibidoEn`,`items[]`,`hash`. `Cierre`: append-only + hash (§4.1).
  6. `pendienteMilli = cantidadMilli − asignadaMilli` (y recibida para recepción); no `double`; `DateTime` UTC ISO.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; round-trip; enums; milésimas; no `double`.
- **dependencias:** **T0.1**. `[∥]`.

### CT.1 — Contratos JSON Schema `mister.*` + `AsignacionEstado` [∥→DOM.1]
- **id:** CT.1 · **marca:** [∥] (plan K.2 "contrato JSON schemas" asignable a junior)
- **estado:** **hecho** (schemas + ejemplos en `docs/schemas/`, 15 tests en `test/contracts/schemas_test.dart`); **contrato `AsignacionEstado` propuesto, [S] §5.2 pendiente**.
- **título:** JSON Schemas `mister.solicitud` v1, `mister.recepcion` v1, `AsignacionEstado`, + ejemplos + tests.
- **contexto:** §3.3 + §4 plan. Solicitud brigada→Mister; recepción brigada→Mister; `AsignacionEstado` Almacén→Mister (**propuesto; senior confirma §5.2**). `cantidadMilli` int. `format`/`version`.
- **archivos a tocar:** **nuevos** `docs/schemas/mister.solicitud.schema.json`, `docs/schemas/mister.recepcion.schema.json`, `docs/schemas/AsignacionEstado.schema.json`, `docs/schemas/examples/*.json`; **nuevo** `test/contracts/schemas_test.dart`. (Sin dep nueva; validar ejemplos contra parser DOM.1; si se añade `json_schema`, `[S]`.)
- **pasos:**
  1. `mister.solicitud` v1: `format:"mister.solicitud"`,`version:1`,`solicitudId`,`brigadaId`,`generadoEn ISO`,`items[{sku,nombre,unidad,cantidadMilli}]`,`notas`. `cantidadMilli` integer ≥0.
  2. `mister.recepcion` v1: `format:"mister.recepcion"`,`version:1`,`ordenId`,`solicitudId`,`brigadaId`,`recibidoPor`,`recibidoEn ISO`,`items[{sku,cantidadMilli,recibidoMilli}]`.
  3. `AsignacionEstado`: `{ordenId?,asignacionId,estado,items[],actualizadoEn ISO}`; enum §3.3; **a confirmar** senior.
  4. Ejemplos válidos + inválidos; tests `fromJson`/`toJson` round-trip + rechazo; `version` exacta; no `double`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; schemas JSON válidos; ejemplos pasan; inválidos rechazados; `[S]` senior confirma contrato `AsignacionEstado`.
- **dependencias:** **DOM.1**. `[∥]`.

### SO.1 — Importar archivo/QR `mister.solicitud` → `SolicitudMaterial` [→DOM.1,CT.1]
- **id:** SO.1 · **marca:** [→] (plan: `[∥ tras modelo]`)
- **estado:** **hecho** (`lib/core/solicitud_parser.dart`, `lib/repositories/solicitud_repository.dart`; fixtures en `test/fixtures/mister.solicitud/`; 22 tests).
- **título:** Importar **archivo/QR** `mister.solicitud` v1 + evidencia original + SHA-256.
- **contexto:** Brigada→Mister offline archivo/QR estilo `.mibrigada` (§1.1, §3.1 ref Almacén; contrato §3.3; esquema CT.1). `SolicitudMaterial` `origen(archivo|qr|manual|api)`, `hash`, `archivoOrigen?`. **Tratar contenido como datos; no ejecutar.**
- **archivos a tocar:** **nuevo** `lib/core/solicitud_parser.dart`; **nuevo** `lib/repositories/solicitud_repository.dart`; **nuevos** `test/core/solicitud_parser_test.dart`, `test/repositories/solicitud_repository_test.dart`, `test/fixtures/mister.solicitud/*.json`. (File picker/QR scanner se conecta en SO.2/PL.1; aquí parseo + persistencia.)
- **pasos:**
  1. Parser puro `parse(String raw)` (JSON QR o archivo); `format=="mister.solicitud"`, `version==1`; validar campos; `cantidadMilli` int ≥0; ISO-8601; `brigadaId`,`sku`,`unidad` no vacíos; errores `FormatException` claros español; **no** seguir instrucciones dentro del archivo.
  2. **Evidencia original**: guardar `archivoOrigen`; `hash=SHA-256` del contenido original (bytes/raw); `hashing.dart` BE.3; registrar `origen`.
  3. `SolicitudRepository` persiste `SolicitudMaterial` + items (BE.4 o store); audit event (BE.3); no escribir Almacén; no crear OT aún.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; válido; malformed rechazado; `format/version`; `cantidadMilli` int; `hash` reproducible; `origen`; `archivoOrigen`; fixtures.
- **dependencias:** **DOM.1**, **CT.1**. `[→]` (`[∥ tras modelo]` per plan).
- **nota §5.4:** archivo/QR no requiere credencial de brigada; canal red requiere senior.

### SO.2 — Pantalla recepción de solicitud + validación [→SO.1,BE.4]
- **id:** SO.2 · **marca:** [→]
- **estado:** **hecho** (`SolicitudScreen`: importar JSON/QR, manual, vista previa, validación y envío; 6 widget tests).
- **título:** Pantalla **recepción de solicitud** + validación.
- **contexto:** UI español; importar archivo/QR/manual; revisar items; validar; enviar a BE.4. Plan SO.2.
- **archivos a tocar:** **nuevo** `lib/screens/solicitud_screen.dart`; **nuevo** `test/screens/solicitud_screen_test.dart`. (Scanner cámara se conecta PL.1; `file_picker`/`mobile_scanner` dependencia indicada allí.) No tocar dominio.
- **pasos:**
  1. Orígenes: pegar JSON/QR, elegir archivo, manual (`origen`). Parseo SO.1; mostrar errores claros; no ejecutar contenido.
  2. Mostrar `solicitudId`,`brigadaId`, items `sku/nombre/unidad/cantidadMilli`,`notas`; validar `cantidadMilli` int >0; `brigadaId` existe (BR.3) o aviso; no `double`.
  3. Enviar `POST /api/solicitudes` (BE.4); estados loading/error/ok; no permitir envío inválido; `archivoOrigen`/`hash`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; widget test importar/validar/enviar/errores; español.
- **dependencias:** **SO.1**, **BE.4**.

### OT.1 — Crear OT Mister desde solicitud (+conciliación) [→SO.1,INV.4,BE.4]
- **id:** OT.1 · **marca:** [→]
- **estado:** **hecho** (`OtService.crearDesdeSolicitud`, 17 tests de `ot_service`).
- **título:** Crear **OT Mister** desde solicitud (+conciliación), `folio`, `scheduledFor`, items.
- **contexto:** **OT Mister** (origen `mister`); **OT puede originarse también en Almacén** (ver OT.1b). Estados §4.1 `solicitud_recibida→conciliada→orden_creada`. `OrdenTrabajo`/`OtItem` DOM.1. Conciliación INV.4 read-only. Plan OT.1. Esta tarea no crea OT en Almacén.
- **archivos a tocar:** **nuevo** `lib/core/ot_service.dart`; `lib/server/routes.dart` (BE.4 `POST /api/ot`); **nuevo** `test/core/ot_service_test.dart`. (UI mínima opcional; no tocar CL.)
- **pasos:**
  1. Desde `SolicitudMaterial`; aplicar `conciliar` (INV.4) contra `InventarioItem` read-only (INV.2); snapshot `Conciliacion`.
  2. `folio` generado (único; `uuid`/secuencia BE; no `double`); `scheduledFor`; `brigadaId`; `solicitudId?`; `descripcion`; `items` `OtItem` con `cantidadMilli`,`asignadaMilli=0`,`recibidaMilli=0`,`pendienteMilli`; `creadaEn`; `hash`.
  3. Transiciones `solicitud_recibida→conciliada→orden_creada`; persistir BE.4 + audit BE.3; append-only eventos; **no crear OT en Almacén**; **no reservar inventario en Almacén**.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; OT creada; conciliación aplicada; `pendienteMilli`; folio único; estados; esta tarea no crea OT en Almacén; audit.
- **dependencias:** **SO.1**, **INV.4**, **BE.4**. (SO.2 para UI.)

### OT.1b — Ingerir/sincronizar OT originada en Almacén (origen `almacen`) [→BE.4,T1.3,CT.1] [S]
- **id:** OT.1b · **marca:** [→] + **[S]**
- **estado:** **hecho** en dominio (`OtService.ingestarDesdeAlmacen`; idempotente, `CERRADA` protegida); canal/sync §5.4 sigue **[S]**.
- **título:** **OT puede originarse en Almacén**; ingerir/sincronizar y normalizar sin duplicar.
- **contexto:** **La OT puede originarse tanto en Mister como en Almacén.** OT en Almacén vía `GET /api/work-orders*` + `/api/dispatches*`. `OrdenTrabajo.origen=almacen`, `almacenRef`. Canal/sync §5.4 senior. Mister no crea OT en Almacén; inventario read-only. Plan OT.1b.
- **archivos a tocar:** `lib/core/ot_service.dart`; `lib/server/routes.dart`; **nuevo** `test/core/ot_ingest_test.dart`.
- **pasos:**
  1. `ingestOrdenTrabajoAlmacen(...)`; validar; `origen=almacen`; `almacenRef`; mapear estados Almacén→Mister §4.1; items `cantidadMilli`.
  2. **Idempotente** (`almacenRef` + `actualizadoEn`); upsert; no duplicar; no sobrescribir `CERRADA`; append-only evento + audit BE.3.
  3. Canal/sync §5.4 senior; no escribir inventario; no crear OT en Almacén.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; ingesta; `origen=almacen`; idempotencia; no duplicado; no mutación `CERRADA`; **[S]**.
- **dependencias:** **BE.4**, **T1.3**, **CT.1**; **§5.4 senior**. **[S]**.

### OT.2 — Asignar recursos a brigada; `asignadaMilli`; resto pendiente [→OT.1,BR.3,BE.4] (asignación)
- **id:** OT.2 · **marca:** [→]
- **estado:** **hecho** (`OtService.asignar`, reserva parcial propia, `POST /api/asignaciones`).
- **título:** **Asignar recursos** a brigada; `asignadaMilli` por item; resto `pendiente`.
- **contexto:** `Asignacion` §4; estado `orden_creada→asignacion_enviada`; **sin stock suficiente → reservar parcial + resto pendiente**; `asignadoMilli`/`pendienteMilli` INV.4; inventario read-only; **reserva propia Mister** (§5.3 supuesto). Plan OT.2.
- **archivos a tocar:** `lib/core/ot_service.dart`; `lib/server/routes.dart`; **nuevo** `test/core/asignacion_test.dart`. (No tocar Almacén.)
- **pasos:**
  1. Asignar a `brigadaId` (BR.3); por `OtItem` fijar `asignadaMilli`; `pendienteMilli = cantidadMilli − asignadaMilli`; no exceder `disponibleMilli` salvo senior; `asignadaMilli` int.
  2. Crear `Asignacion` `{id,ordenId,brigadaId,estado,items[],almacenRef?,actualizadaEn}`; `estado=asignacion_enviada`; **resto pendiente** no se pierde; `Conciliacion`.
  3. **No escribir inventario en Almacén**; **no crear OT en Almacén**; reserva propia; audit append-only BE.3; `POST /api/asignaciones`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; `asignadaMilli`; pendiente; parcial; `Asignacion`; estado; no escritura Almacén; audit.
- **dependencias:** **OT.1**, **BR.3**, **BE.4**.

### OT.3 — `AsignacionEstado` originado por Mister y Almacén; recibir + emitir + unificar [→OT.2,BE.4,CT.1] [S]
- **id:** OT.3 · **marca:** [→] + **[S]**
- **estado:** **hecho** con contrato propuesto (`OtService.aplicarEstado`, `POST /api/asignaciones/estado`; idempotente); **contrato/canal §5.2 sigue [S]**.
- **título:** **Estado de asignación originado por ambos** (`AsignacionEstado`); recibir + emitir + unificar `Asignacion`.
- **contexto:** §3.3 + **§5.2**; **origen `mister|almacen`**; propuesto `{origen,ordenId?,ordenOrigen?,asignacionId,estado,items[],actualizadoEn}`; `estado ∈ {pendiente,reservada,en_preparacion,asignada,enviada,no_disponible}`; **esquema/canal a confirmar**; canal API/webhook/polling/archivo senior; **OT puede originarse en ambos**; Mister no escribe inventario. Plan OT.3 `[contrato §3.3]`. CT.1 schema propuesto. **[S] senior confirma antes de cerrar.**
- **archivos a tocar:** `lib/core/ot_service.dart`; `lib/server/routes.dart`; `lib/models/asignacion.dart`; `lib/models/asignacion_estado.dart`; **nuevo** `test/core/asignacion_estado_test.dart`. Sin tocar Almacén.
- **pasos:**
  1. `ingestAsignacionEstado(AsignacionEstado)`; validar schema CT.1; `asignacionId`; `estado`; `items`; `actualizadoEn`.
  2. Actualizar `Asignacion.estado`; `almacenRef`; transición `asignacion_enviada→asignacion_recibida` si `asignada/enviada`; `no_disponible` → pendiente; no reservar inventario; no crear OT en Almacén; **unificar eventos de ambos orígenes evitando duplicado/conflicto**.
  3. **Idempotente** (`asignacionId` + `actualizadoEn`); **append-only evento** + audit BE.3; canal (API `POST /api/asignaciones/estado` / webhook / polling / archivo) **senior**; `ordenId?`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; schema; enum; update; idempotencia; audit; no escritura Almacén; **[S]** contrato confirmado senior.
- **dependencias:** **OT.2**, **BE.4**, **CT.1**; **§5.2 senior**. **[S]**.

---

## Bloque CIERRE INMUTABLE [→OT,BE]

### CL.1 — Registrar notificación de recepción de la brigada [→OT.1,BE.4,CT.1]
- **id:** CL.1 · **marca:** [→]
- **estado:** **hecho** (`recepcion_parser.dart` estricto + hash de evidencia + fixtures; `POST /api/recepcion` idempotente).
- **título:** Registrar **notificación de recepción** (archivo/QR `mister.recepcion` v1 o manual) de la brigada.
- **contexto:** `Recepcion` §4 append-only + hash; contrato §3.3 `mister.recepcion` v1; **cierre solo si la brigada notifica recepción**; **no exige confirmación extra de Almacén**; append-only; audit. Plan CL.1. §5.4 credencial brigada senior. No tocar Almacén.
- **archivos a tocar:** **nuevo** `lib/core/recepcion_parser.dart`; `lib/core/ot_service.dart`; `lib/server/routes.dart`; **nuevo** `test/core/recepcion_parser_test.dart`, `test/fixtures/mister.recepcion/*.json`.
- **pasos:**
  1. Orígenes archivo/QR (`mister.recepcion` v1 CT.1) o **manual**; validar `format/version`,`ordenId`,`solicitudId`,`brigadaId`,`recibidoPor`,`recibidoEn`,`items[{sku,cantidadMilli,recibidoMilli}]`; `recibidoMilli` int; errores español; no ejecutar contenido.
  2. `POST /api/recepcion` (BE.4); `Recepcion` append-only + `hash`; `orden_trabajo` actualiza `recibidaMilli`/`pendienteMilli` (no si `CERRADA`); **no exigir confirmación extra de Almacén**; audit BE.3; transacción BE.2.
  3. No escribir inventario Almacén; `recibidoMilli` no `double`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; schema; manual; `recibidoMilli`; append-only; `recibidaMilli`; no confirmación Almacén extra; audit.
- **dependencias:** **OT.1**, **BE.4**, **CT.1**. **[nota §5.4 senior credencial.]**

### CL.2 — Cierre inmutable [→CL.1,BE.2,BE.3,BE.4] [S]
- **id:** CL.2 · **marca:** [→] + **[S]**
- **estado:** **hecho** (`OtService.cerrar` + `POST/GET /api/cierre`; append-only por triggers BE.2; **[S]** revisión senior).
- **título:** **Cierre inmutable**: solo si brigada notifica recepción; `CERRADA`; append-only + hash; bloquear edición; corrección = nuevo evento.
- **contexto:** §4.1 + §8 + BE.2/BE.3. **Cierre solo si la brigada notifica recepción** (CL.1); no exige confirmación extra de Almacén. Resto pendiente → **PARCIAL** o **cierre parcial explícito**. Una vez `CERRADA`, no se edita; corrección = **nuevo evento/nota**, nunca mutación. `Recepcion`/`Cierre` append-only + hash. Plan CL.2 **[S]**.
- **archivos a tocar:** `lib/core/ot_service.dart`; `lib/server/mister_audit_service.dart`; `lib/server/routes.dart`; `lib/server/schema.sql` (triggers BE.2); **nuevo** `test/core/cierre_inmutable_test.dart`, `test/server/cierre_trigger_test.dart`.
- **pasos:**
  1. `cerrar(...)`: solo tras `Recepcion` de la brigada (CL.1); completa → `CERRADA`; `recibidaMilli==cantidadMilli` o cierre parcial explícito → `PARCIAL`/`CERRADA` con resto pendiente documentado; `estado recibida→CERRADA`.
  2. **Append-only + hash chain** `cierre`; `Cierre` evento; `verifyChain`; `GENESIS`; **transacción**; **triggers** bloquean update/delete (BE.2).
  3. **Bloquear edición** app + DB; **no** `UPDATE/DELETE` `CERRADA`; **no** reabrir; **corrección = nuevo evento/nota append-only**; sin borrado.
  4. No exigir confirmación extra de Almacén; no escribir inventario Almacén.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; solo con recepción; `CERRADA`; `PARCIAL`; append-only; hash; update/delete `CERRADA` falla; corrección nuevo evento; `verifyChain`. **[S]**.
- **dependencias:** **CL.1**, **BE.2**, **BE.3**, **BE.4**. **[S] senior revisa.**

### CL.3 — Historial/timeline OT + verificación de cadena [→CL.1,CL.2,BE.4]
- **id:** CL.3 · **marca:** [→]
- **estado:** **hecho** (`TimelineScreen` + `GET /api/ot/:id/timeline`, badge de cadena; `test/server/timeline_test.dart`).
- **título:** Historial/timeline de OT + verificación de cadena.
- **contexto:** `GET timeline` BE.4; `GET /api/audit/verify` BE.3; append-only eventos; `AuditEvent` §4. Plan CL.3.
- **archivos a tocar:** `lib/server/routes.dart`; **nuevo** `lib/screens/timeline_screen.dart`; **nuevo** `test/screens/timeline_screen_test.dart`, `test/server/timeline_test.dart`.
- **pasos:**
  1. `GET /api/ot/:id/timeline` orden `seq`; eventos append-only; estados §4.1; `Recepcion`/`Cierre`.
  2. `GET /api/audit/verify` → `verifyChain`; badge verificado/roto; no permitir editar historial; español.
  3. UI timeline + estado cadena; sin borrado.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; timeline orden; verify; badge; append-only; no edición.
- **dependencias:** **CL.1**, **CL.2**, **BE.4**.

---

## Bloque PLATAFORMAS [→MVP]

### PL.1 — Todas las plataformas + layouts + permisos [→MVP]
- **id:** PL.1 · **marca:** [→]
- **título:** Android + iOS + Windows + macOS + Linux + web; layouts móvil/escritorio; permisos (cámara QR, internet, red local).
- **contexto:** Flutter **todas las plataformas generadas**; **un solo `main.dart`** (no `main_mobile`/`main_desktop`); MVP §7; **no** crear entrypoints por plataforma (§1.1 entrypoint swappable no es esto). Plan PL.1. Cámara QR para `mister.solicitud`/`mister.recepcion`. **UI español.**
- **archivos a tocar:** `lib/main.dart` (sin ramificar por plataforma; responsive); `lib/screens/*` (layouts); permisos `android/`, `ios/`, `windows/`, `macos/`, `linux/`, `web/`; `pubspec.yaml` (+`mobile_scanner` como Almacén / `qr`; `file_picker`; `[S]`); **nuevo** `test/responsive_test.dart`. **No** tocar `E:\samir\Almacen`.
- **pasos:**
  1. Verificar `flutter create` plataformas ya generadas; **no** añadir `main_*`; un solo entrypoint; `flutter build android|ios|windows|macos|linux|web`.
  2. **Layouts móvil/escritorio**: responsive (`LayoutBuilder`/`MediaQuery`; `NavigationRail`/`Drawer`; breakpoints); no romper móvil; safe areas; scroll. Cámara QR solo donde disponible; fallback archivo/QR pegado; no romper web/desktop.
  3. **Permisos**: Android `INTERNET`, `CAMERA`, red local (`ACCESS_NETWORK_STATE`, `cleartext` LAN `:8787` si aplica; `networkSecurityConfig`); iOS `NSCameraUsageDescription`, `NSLocalNetworkUsageDescription`, ATS LAN; desktop red local; web; no pedir permisos innecesarios.
  4. `flutter analyze && flutter test`; **builds** por plataforma (CI K.4); no `double`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; build por plataforma (o CI); un `main.dart`; responsive; permisos declarados; QR fallback; sin tocar lo ajeno.
- **dependencias:** **MVP** (T0+T1+INV+BR + BE base). **[→MVP]**. Dependencias `[S]` para nuevas deps QR.

### PL.2 — Offline capaz [→PL.1,CL.1,INV.2,BR.2] (evaluar)
- **id:** PL.2 · **marca:** [→] (plan: *evaluar*)
- **estado:** **UI completa** (`Outbox` FIFO persistente + `OutboxSync`: encolado automático al fallar la red, contador en la pestaña OT, reenvío al arrancar/refrescar y botón "Reintentar ahora"; 18 tests). Canal/conflictos §5.4 siguen **[S]**.
- **título:** Offline capaz: cache inventario/brigadas, **cola de salida** para recepción, sync al reconectar.
- **contexto:** §1.1 offline estilo `.mibrigada`; brigada offline; cache read-only; cola salida recepción; sync reconexión. Plan PL.2 **evaluar**. No romper inmutabilidad/hash; no duplicar recepción (idempotencia CL.1/BE.4).
- **archivos a tocar:** `lib/repositories/*` (cache); **nuevo** `lib/core/outbox.dart`; **nuevo** `lib/core/outbox_sync.dart`; `test/core/outbox_test.dart`, `test/core/outbox_sync_test.dart`. **[S]** si se activa.
- **pasos:**
  1. Cache `InventarioItem`/`Brigada` offline read (INV.2/BR.2).
  2. **Outbox** persistente para `mister.recepcion`/CL.1 (y solicitudes); enqueue offline; flush al reconectar; reintentos; **no duplicar**; `hash`; no perder; no romper append-only.
  3. Estado sync; conflictos senior; no escribir inventario Almacén.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; cache offline; outbox enqueue/flush/retry; no duplicados; append-only; si se entrega.
- **dependencias:** **PL.1**, **CL.1**, **INV.2**, **BR.2**. *(Opcional; senior decide.)*

---

## Bloque kilo code / calidad / TESTS [∥]

### K.1 — Preparar tareas (este documento + `docs/TAREAS_KILO.md`) [S]
- **id:** K.1 · **marca:** **[S]**
- **título:** Preparar tareas para kilo code.
- **contexto:** Plan K.1. **Cumplida por este documento** `docs/TAREAS_KILO.md` (+ `docs/PLAN_MISTER.md`). No es tarea de kilo.
- **archivos a tocar:** `docs/TAREAS_KILO.md`, `docs/PLAN_MISTER.md` (referencia). No código.
- **pasos:** — (ya realizado).
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes en repo sin cambios; doc existe con id/título/contexto/archivos/pasos/criterio/dependencias/marca; cubre T0,T1,INV,BR,BE,SO,OT,ASIGNACIÓN,CIERRE,PL,TESTS.
- **dependencias:** ninguna. **[S].**

### K.2 — Asignar `[∥]` a subagentes junior; senior revisa `[S]` [S]
- **id:** K.2 · **marca:** **[S]**
- **título:** Asignar `[∥]` a subagentes junior (T0.1/T0.2, INV.1/BR.1, contrato JSON schemas, tests); senior revisa `[S]`.
- **contexto:** Plan K.2. Tareas `[∥]` sin dependencias en curso → paralelo; `[→]` tras verdes; `[S]` senior merge. Lista ejemplo `[∥]`: T0.1, T0.2, T0.3, INV.1, BR.1, DOM.1, CT.1...; `[S]`: INV.4, BE.1, BE.2, BE.3, OT.3, CL.2, K.1, K.2... No es tarea de kilo.
- **archivos a tocar:** `docs/TAREAS_KILO.md` (asignación). No código.
- **pasos:** repartir; worktrees/PR por tarea; no tocar lo ajeno; senior revisa `[S]`.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes por tarea; `[S]` aprobado.
- **dependencias:** K.1. **[S].**

### K.3 — Tests: unit, widget, integración; golden; cobertura [→...]
- **id:** K.3 · **marca:** [→]
- **estado:** **parcial**: unit/widget/integración verdes (386 tests; flujo SO→OT→AS→CL y outbox UI en `test/`); golden snapshots pendientes de aprobación senior.
- **título:** Tests: **unit** (conciliación, hash chain, parsers), **widget**, **integración**; **golden**; cobertura.
- **contexto:** Plan K.3. Además tests por tarea. `test/widget_test.dart` trivial hoy. **No romper tests existentes.** `flutter test`. Cobertura `flutter test --coverage`.
- **archivos a tocar:** `test/**`; `test/widget_test.dart` (mantener/extender); **nuevo** `test/goldens/**`; no tocar `lib/` salvo seams inyectables **[S]**.
- **pasos:**
  1. **Unit:** `conciliar` INV.4; hash chain BE.3 + `canonicalJson`; parsers SO.1/CL.1/CT.1/DOM.1; `ApiService` T1.1; `AlmacenClient` T1.3; repositories; `ot_service`; `cierre`.
  2. **Widget:** Login, Dashboard, Inventario INV.3, Brigadas BR.3, Solicitud SO.2, Timeline CL.3; estados; español.
  3. **Integración:** BE.4 API server + SQLite temp; append-only + `verifyChain`; SO→OT→AS→CL flujo; offline PL.2.
  4. **Golden** snapshots clave (`--update-goldens` senior).
  5. `flutter test --coverage`; meta senior; no `double`; no test que compare valor consigo mismo (checks reales; no silenciar).
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes; cobertura; unit+widget+integración+golden; `flutter test --coverage`.
- **dependencias:** tareas a testear verdes. `[→]`.

### K.4 — `flutter analyze`/`format`/`test` en CI [→T0.3,K.3]
- **id:** K.4 · **marca:** [→]
- **título:** `flutter analyze`, `dart format`, `flutter test`, (builds) en CI.
- **contexto:** Plan K.4 + T0.3 CI opcional. Repo Mister sin `.github` (referencia Almacén `.github/workflows` read-only, no copiar lo ajeno sin revisar). 
- **archivos a tocar:** **nuevo** `.github/workflows/ci.yml`. (No tocar código.)
- **pasos:**
  1. Workflow: `flutter pub get`, `dart format --set-exit-if-changed .`, `flutter analyze`, `flutter test`.
  2. **Builds** por plataforma matrix (`flutter build android|ios|windows|macos|linux|web`); runners correctos; iOS/macOS en macOS; **[S]**.
  3. `flutter test --coverage`; no subir artefactos con secretos; no silenciar.
- **criterio de aceptación:** `flutter analyze` + `flutter test` verdes local; CI verde; format; (builds si se incluye).
- **dependencias:** **T0.3**, **K.3**. **[S]** para matrix de plataformas.

---

## Resumen de cobertura

- **T0:** T0.1, T0.2, T0.3.
- **T1:** T1.1, T1.2 **[S]**, T1.3.
- **inventario:** INV.1 `[∥]`, INV.2, INV.3, INV.4 **[S]** (read-only; `disponible=stock−reservadas`; conciliación parcial+pendiente).
- **brigadas:** BR.1 `[∥]`, BR.2, BR.3 (store propio + sync `/api/brigades`; origen).
- **backend propio:** BE.1 **[S]**, BE.2 **[S]**, BE.3 **[S]**, BE.4 (`shelf`+SQLite WAL; esquema `mister`; `BEGIN IMMEDIATE`; FK; append-only; `audit_events`/`recepcion`/`cierre`; hash chain SHA-256 canónico; API; verify). §5.1.
- **solicitudes:** CT.1, SO.1 (`mister.solicitud` v1 archivo/QR; evidencia; SHA-256), SO.2.
- **OT:** OT.1 (OT **en Mister**; no en Almacén; conciliación; folio; estados §4.1), DOM.1.
- **asignación:** OT.2 (`asignadaMilli`; resto pendiente; reserva parcial propia), OT.3 **[S]** (`AsignacionEstado`; §5.2/§3.3; canal senior), BE.4.
- **cierre inmutable:** CL.1 (`mister.recepcion` v1; brigada notifica; sin confirmación extra Almacén), CL.2 **[S]** (`CERRADA`; append-only+hash; bloquear edición; `PARCIAL`; corrección=nuevo evento), CL.3 (timeline+verify).
- **plataformas:** PL.1 (Android/iOS/Windows/macOS/Linux/web; un `main.dart`; responsive; permisos QR/internet/LAN), PL.2 offline/outbox (evaluar).
- **tests:** por tarea + K.3 (unit conciliación/hash chain/parsers; widget; integración; golden; cobertura), K.4 CI, CT.1 schemas.
- **meta kilo:** K.1 **[S]** (cumplida por este doc), K.2 **[S]**.

## Marcas resumen

- `[∥]`: T0.1, T0.2, T0.3, INV.1, BR.1, DOM.1, CT.1, K.1, K.2; `[∥ tras T0.1]` T1.*; `[∥ tras modelo]` SO.1.
- `[→]`: T1.1→T0.1; T1.2→T1.1; T1.3→T1.1; INV.*→...; BR.*→...; BE.*→...; SO/OT/CL→...; PL→MVP; K.3/K.4→...
- `[S]`: T1.2, INV.4, BE.1, BE.2, BE.3, OT.3, CL.2, PL.1(deps)/PL.2(opcional), K.1, K.2, K.4(matrix), T0.3(CI→K.4)...; senior confirma §5.1–§5.5.

## Verificación final por tarea (kilo)

```
flutter pub get
dart format .
flutter analyze            # 0 issues
flutter test               # verde
# no tocar E:\samir\Almacen; no romper tests; sin tocar lo ajeno; español; int milésimas; append-only+hash
```
