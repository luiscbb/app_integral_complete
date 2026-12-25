# Avance: aislamiento por cuenta y sincronización

## Reanudación vigente — 25/12/2026

Esta sección prevalece sobre las guías y pendientes históricos de más abajo.
El objetivo inmediato es **terminar el cambio seguro de sesión sin cerrar ni
recargar la aplicación**. Todavía no está habilitado: no quitar
`AccountStorage.requiresRestart` hasta proteger y validar el ciclo completo.
Los cambios están locales; conservar los cambios propios y ajenos, incluidos
los de inicio de sesión, `pubspec.yaml` y `assets/login_backgrounds/`.

### Continuación: respuesta tardía de configuración

- `fetchSettings` ahora exige la misma instancia de sesión además del usuario
  y token originales. Descarta una respuesta anterior si se vuelve a iniciar
  sesión con la misma cuenta y el mismo token.
- Aprobó `flutter test --no-pub test\config_session_guard_test.dart`, que cubre
  tanto el cambio de usuario como el nuevo inicio de la misma cuenta con igual
  token. `dart analyze` del repositorio de configuración y la prueba terminó
  sin incidencias. Un primer comando no ejecutó la prueba porque esta versión
  de Flutter no acepta `--build-dir` en `flutter test`; se corrigió el comando.
- **Siguiente ruta identificada:** el ajuste de ventas con existencias
  negativas en Configuración espera una escritura local antes de obtener la
  sesión para sincronizar. Debe conservar el ámbito original durante ambas
  operaciones y evitar que una pantalla antigua escriba con una cuenta nueva.
  Esta ruta aún no se ha corregido ni probado.
- El cambio de sesión sigue bloqueado en producción y no se modificó la base
  real, no se usó Docker ni se instaló APK.

### Continuación: tareas y respuestas tardías

- Se corrigieron los selectores de `test\staff_access_flow_test.dart` para el
  botón actual `INICIAR SESIÓN`. La prueba integral que había fallado aprobó
  completa, también después de los cambios de sesión de esta continuación.
  Los mensajes de permisos denegados y el conflicto simulado PCA01 forman
  parte de sus casos de prueba. Se actualizaron asimismo los selectores de
  `test\staff_login_page_test.dart`, que aprobó.
- `AccountStorage` conserva la operación real de cierre remoto aun si vence el
  tiempo de espera del llamador. El cierre y la reactivación de prueba no
  habilitan otra cuenta mientras esa operación siga pendiente; un fallo remoto
  o una sesión reemplazada durante la espera mantienen el bloqueo. Los flujos
  de administrador y cuentas gestionadas usan esa operación coordinada.
- Inicio de sesión, splash e inicio de administrador conservan una vista de
  preferencias ligada a la activación original. Las tareas anteriores no
  pueden aplicar preferencias a una cuenta nueva. Las comprobaciones de
  sesión del inicio y splash distinguen también un nuevo inicio del mismo
  usuario. Inicio descarta contadores y configuración tardíos de una pantalla
  anterior.
- El canal de productos conserva el ámbito y un identificador de propietario:
  ignora eventos de una sesión anterior, incluso entre usuarios del mismo
  billar, y la destrucción de una pantalla antigua no cierra el canal nuevo.
- Aprobaron juntas 10 pruebas: `test\account_signout_race_test.dart`,
  `test\account_storage_reactivation_test.dart`, `test\account_storage_test.dart`,
  `test\managed_account_sign_out_test.dart`, `test\logout_scope_test.dart`,
  `test\splash_session_change_test.dart`, `test\staff_login_page_test.dart`,
  `test\owner_login_logo_test.dart`, `test\owner_storage_startup_test.dart` y
  `test\owner_offline_startup_test.dart`. Cubren cierre remoto retrasado o
  fallido, una cuenta reemplazada antes de su respuesta, una tarea suspendida
  hasta la activación de otra cuenta, A→B→A, eventos antiguos y arranque.
  Se volvió a ejecutar y aprobar `test\logout_scope_test.dart` tras ajustar
  la pantalla anterior. `dart analyze` de los archivos afectados y las pruebas
  terminó sin incidencias.
- Un primer lanzamiento concurrente de Flutter falló porque el proceso de la
  prueba integral tenía abierto `sqlite3.dll`; se esperó a que terminara y se
  ejecutaron de nuevo las 10 pruebas, que aprobaron. Durante el desarrollo se
  sustituyó una conexión realtime local de prueba por un canal simulado para
  evitar que su limpieza bloqueara el test.
- **El cambio de sesión sigue desactivado en la app.** Estas guardas no cubren
  todavía todas las tareas, pantallas y servicios compartidos; además sigue
  pendiente la recuperación idempotente de retiros. No se modificó la base
  real, no se usó Docker y no se instaló APK.

### Continuación: cierre y reactivación del almacenamiento

- Al cerrar sesión se invalida inmediatamente el ámbito anterior. Después se
  esperan las escrituras pendientes de preferencias y el cierre de SQLite,
  incluidas sus transacciones en curso, antes de liberar el almacenamiento.
  Los cierres simultáneos comparten la misma operación; si se solicita el
  cierre durante una activación, se espera a que esa activación termine.
- Cada activación tiene una identidad irrepetible. Las bases anteriores no
  vuelven a ser válidas al regresar a la misma cuenta. Una migración anterior
  confirmada no se repite al reabrir. Mientras no hay ámbito activo, las
  preferencias ordinarias quedan bloqueadas en vez de exponer valores antiguos.
- Si falla una escritura de preferencias, el cambio de cuenta queda bloqueado
  y requiere reiniciar; una falla de cierre de SQLite conserva el bloqueo y
  permite intentar de nuevo el cierre. Los flujos de administrador y cuentas
  gestionadas esperan el cierre local e informan sus errores.
- Aprobaron juntas 13 pruebas de `test\account_storage_reactivation_test.dart`,
  `test\account_database_close_test.dart`, `test\account_storage_test.dart`,
  `test\account_storage_offline_test.dart`, `test\scoped_preferences_test.dart`,
  `test\legacy_preferences_snapshot_test.dart` y `test\logout_scope_test.dart`.
  Cubren transacción y preferencia pendientes, A→B→A entre usuarios del mismo
  billar, reingreso, activación interrumpida, fallos de escritura y cierre,
  migración y cierre remoto con tiempo agotado. También aprobó por separado
  `test\managed_account_sign_out_test.dart`. `dart analyze` de los archivos
  afectados y las pruebas nuevas terminó sin incidencias.
- La prueba integral `test\staff_access_flow_test.dart` falló inicialmente por
  el texto antiguo `ENTRAR`. Fue corregida y aprobó después; ver la
  continuación vigente de tareas y respuestas tardías.
- **Todavía no está habilitado el cambio de sesión en la app.** La reactivación
  se probó únicamente con `allowReactivationForTesting`; en producción se
  conserva `requiresRestart`. Aún deben aislarse las tareas y pantallas que
  acceden a servicios compartidos tras una espera y coordinar las respuestas
  tardías del cierre remoto. Tampoco se resolvió la idempotencia de retiros.
  No se modificó la base real ni se instaló APK.

### Continuación: temporizadores de sincronización

- Los temporizadores y las solicitudes automáticas acumuladas durante un
  ciclo conservan la sesión, el token, el billar y la generación originales.
  Se descartan si el ámbito cambió, en vez de iniciar el trabajo bajo la
  cuenta nueva. Las solicitudes nuevas de la cuenta actual siguen funcionando.
- La sincronización manual que encuentra otro ciclo en curso ahora espera a
  que termine y ejecuta su propio ciclo; si su sesión cambió durante la espera,
  informa el error. Esto evita dar por terminada una solicitud de la cuenta
  nueva solo porque acabó el ciclo de una cuenta anterior.
- Aprobaron juntas `test\sync_timer_session_scope_test.dart` y
  `test\player_pending_sync_scope_test.dart` (dos pruebas). La primera cubre
  A→B→A, nuevo inicio de la misma cuenta, temporizador y solicitud antiguos,
  solicitud manual de la cuenta nueva y arranque sin Supabase inicializado.
  La segunda se volvió a ejecutar porque este cambio afecta directamente el
  ciclo general de sincronización; conserva la marca del jugador pendiente si
  cambia la sesión. Son pruebas locales con Supabase simulado.
- `dart analyze` de `sync_service.dart` y la prueba nueva terminó sin
  incidencias. Los mensajes de sesión descartada y de Supabase sin inicializar
  son esperados en esa prueba. No se modificó la base real ni se instaló APK.
- Sigue pendiente coordinar la desactivación de SQLite y preferencias, las
  tareas y pantallas restantes y los cierres remotos tardíos. No retirar
  `AccountStorage.requiresRestart` ni dar por terminada la fase por este
  avance. La recuperación idempotente de retiros sigue pendiente.

### Continuación: conceptos de caja

- La lectura, alta, cambio de nombre y eliminación de conceptos conservan la
  sesión y el billar originales. Las escrituras locales comprueban el ámbito
  dentro de la transacción. La descarga en segundo plano usa el token original
  y descarta la respuesta si cambió el ámbito; al renombrar no se inicia el
  borrado remoto del nombre anterior si la sesión cambió tras el alta remota.
  La lectura local filtra los conceptos por billar.
- Aprobó `flutter test --no-pub test\reports_concepts_session_test.dart`:
  operaciones locales bloqueadas con cambio A→B→A, reingreso de la misma
  cuenta durante una descarga, interrupción entre las dos operaciones remotas
  del renombrado, token y billar originales, y alta, renombrado, eliminación
  y descarga normales. Es una prueba local con Supabase simulado, no una
  prueba en teléfonos ni en la base real.
- `dart analyze` del repositorio y de esa prueba terminó sin incidencias.
  Las fallas de red del catálogo siguen registrándose como antes: no se
  implementó una cola durable para altas, cambios o eliminaciones remotas.
  Un renombrado interrumpido después del alta remota requiere verificar ambos
  nombres antes de repetir. No se modificó la base real ni se instaló APK.

### Continuación: consultas de informes

- Las lecturas de ventas, compras, movimientos de inventario, retiros, flujo
  de caja y utilidad ahora conservan la sesión, el billar y la generación
  originales. Rechazan el resultado si cambia cualquiera de ellos durante la
  operación; los informes compuestos también comprueban el ámbito entre
  consultas. Los registros locales de movimientos y retiros, así como la
  apertura, cierre y retiro parcial de turnos, validan el ámbito dentro de una
  transacción; si ya se confirmó antes del cambio de sesión, se advierte que
  hay que verificar antes de repetir. La consulta del turno abierto también
  verifica el ámbito. Esto **no** cubre aún todo `ReportsRepository` ni la
  sincronización remota de retiros.
- Aprobaron juntas `test\reports_business_scope_test.dart` y
  `test\cash_operations_test.dart` (nueve pruebas), incluso después de proteger
  las escrituras. Las regresiones cubren cambios A→B→A y reingreso de la misma
  cuenta durante lecturas y transacciones bloqueadas, y comprueban que no se
  cierren turnos ni se creen movimientos antiguos. La regresión de caja falló
  antes de las nuevas guardas y aprobó después. El mock de informes registra
  avisos esperados de Supabase sin inicializar.
- `dart analyze` del repositorio y `test\reports_business_scope_test.dart`
  terminó sin incidencias. Al incluir `test\cash_operations_test.dart` informó
  una sugerencia de estilo preexistente en el `if` de cierre de sesión; está
  también en `HEAD` y no se cambió. `git diff --check` pasó.
- **Pendiente de seguridad funcional en retiros:** `pushOutflowToCloud` inserta
  sin una clave idempotente cuando no hay `cloud_id`. Si el servidor confirma
  pero se pierde la respuesta o cambia la sesión antes de guardar el ID, un
  reintento podría duplicar el retiro. No aplicar una guarda que simplemente
  deje el registro pendiente de reintento: primero diseñar una recuperación
  verificable o revisión manual que no duplique movimientos, sin desplegar SQL
  ni modificar la base real sin autorización.

### Pruebas aprobadas de la última continuación

El 24/12/2026 se protegieron las altas, ediciones y archivos locales de
jugadores con transacciones y la sesión original; también las operaciones
remotas de jugadores y encargados, sus consultas y la sincronización de un
jugador lanzada por `PlayerRepository`. Si una respuesta remota llega después
del cambio de sesión, se advierte que la operación pudo haberse completado
antes de repetirla. Si falla la asociación local posterior a un registro
remoto, se informa que el registro ya quedó en el servidor.

Validaciones locales realizadas en esta continuación:

| Prueba | Lo que se comprobó |
| --- | --- |
| `test\player_session_isolation_test.dart` | Rechazo de altas, ediciones y archivos locales bloqueados al cambiar de usuario; respuesta remota tardía en operaciones de jugadores y encargados; consultas antiguas de rol, encargados y perfil; asociación local inexistente; operaciones locales normales; y sincronización remota confirmada cuya marca local queda pendiente si cambia la sesión. El error registrado por esa última interrupción es esperado. |
| `test\legacy_manager_filter_test.dart` | Se conserva el filtro de encargados sin incluir usuarios de personal, con sesión autenticada. |
| `test\player_manual_cache_test.dart` | Se conserva la caché de jugadores y su uso sin red tras modificar el repositorio. El error simulado de conexión es esperado. |
| `test\player_pending_sync_scope_test.dart` | En el ciclo general de `SyncService`, una respuesta remota confirmada no marca el jugador local si la sesión cambia durante la espera de SQLite; al volver a la sesión original se sincroniza. |

Las primeras tres pruebas aprobaron juntas. Tras ampliar la primera, volvió a
aprobar; la cuarta se ejecutó y aprobó por separado. `dart analyze` del
repositorio de jugadores y sus dos pruebas modificadas, y de `sync_service.dart`
con la prueba aislada, no encontró incidencias. Son pruebas con servicios
simulados y base local temporal, no pruebas en teléfonos ni en la base real.

La regresión se reprodujo primero dentro de `test\sale_business_sync_test.dart`:
antes de corregir el ciclo general marcaba indebidamente el jugador como
sincronizado; después conservó el pendiente. La prueba extensa **no aprobó
completa**: más adelante espera que todo el resumen de caja permanezca igual
al agregar una compra a crédito, pero `creditPurchases` cambia de 0 a 250.
Esa expectativa ya estaba en `HEAD` y el repositorio de informes no se cambió
en esta continuación. No se alteró esa expectativa; investigar su intención
antes de considerarla aprobada. La prueba extensa se dejó sin cambios y la
regresión de jugadores quedó en la prueba aislada anterior.

#### Validación anterior — 23/12/2026

Se ejecutaron localmente, con `flutter test --no-pub` y una configuración de
compilación aislada. No equivalen a pruebas en teléfonos ni en la base real.

| Prueba | Lo que se comprobó |
| --- | --- |
| `test\provider_business_sync_test.dart` | Las cinco consultas de proveedores y compras rechazan resultados tras un cambio A→B→A durante la espera; también pasan los casos existentes de compras, proveedores y sincronización. |
| `test\manual_match_sync_test.dart` | El historial rechaza una sesión anterior durante la apertura de la base o una lectura bloqueada, incluso al volver a entrar con el mismo usuario; pasan los casos existentes de partidas y cola. |
| `test\player_manual_cache_test.dart` | Una descarga o escritura en caché interrumpida por una nueva sesión no aplica los datos anteriores; se conserva la consulta de caché sin conexión. El error de red mostrado por el mock es esperado. |

Las tres regresiones nuevas fallaron antes de sus guardas y aprobaron después.
También aprobó `dart analyze` para cada repositorio modificado y su prueba:
`purchases_repository.dart` con `provider_business_sync_test.dart`,
`match_repository.dart` con `manual_match_sync_test.dart`, y
`player_repository.dart` con `player_manual_cache_test.dart`.
`git diff --check` terminó correctamente. Los mensajes de errores simulados
de red o de mocks no convierten una prueba aprobada en una prueba de producción.

En continuaciones anteriores también se registraron como aprobadas las pruebas
de productos, promociones, sincronización, mesas, ventas y acceso indicadas en
la sección «Cambio de sesión sin reiniciar» más abajo. **No volver a ejecutar
pruebas aprobadas ni rehacer código validado por rutina**. Si un cambio nuevo
afecta directamente una conducta o sus dependencias, ejecutar las pruebas
mínimas pertinentes y agregar una regresión para la conducta nueva; registrar
el resultado. Si no se cambia código, no ejecutar pruebas por costumbre.

### Siguiente trabajo y límites

1. Revisar `git status --short` y los cambios relevantes, sin revertirlos.
   Continuar por las rutas aún no aisladas, en particular la recuperación
   segura de retiros descrita arriba, las demás rutas restantes de informes,
   otras marcas del ciclo general de `SyncService`, proveedores y pantallas
   que conservan resultados asíncronos, juegos y los demás repositorios.
2. Diseñar e implementar la desactivación/reactivación segura de SQLite y
   preferencias, la invalidación irreversible de sesiones previas y la
   coordinación de tareas y pantallas. Probar operaciones pausadas, A→B→A,
   reingreso de la misma cuenta, usuarios del mismo negocio, sincronización y
   fallos de cierre. No declarar completo el cambio solo por guardas parciales.
3. La venta y el descuento de stock del propietario siguen sin ser atómicos.
   Mantener `STAFF_TABLE_RESERVED_CHECKOUT=false`; no presentar el cobro
   protegido como listo para producción.
4. No usar Docker ni escribir en la base real, desplegar SQL o modificar
   permisos sin una nueva autorización específica. El vaciado ya autorizado
   fue realizado; no autoriza escrituras posteriores.
5. El usuario ya autorizó instalar la APK actualizada en ambos teléfonos y
   borrar **solo los datos locales de la app después de actualizar**, pero
   pidió completar primero el cambio de sesión. Todavía no se instaló ni se
   borraron datos locales. No usar la APK anterior como actualizada ni
   interrumpir procesos ajenos.
6. No hacer commit ni push salvo petición explícita. Actualizar este documento
   al terminar cada avance, diferenciando pruebas aprobadas, pendientes y
   limitaciones; no registrar una prueba como aprobada si no se ejecutó.

### Mensaje recomendado para continuar

> Continúa desde «Reanudación vigente» de AVANCE_AISLAMIENTO.md. Revisa el
> árbol y conserva todos los cambios. Termina el aislamiento para cambiar de
> sesión sin cerrar ni recargar la app. No rehagas código validado ni repitas
> pruebas aprobadas por rutina; ejecuta solo las afectadas por cambios nuevos
> y documenta sus resultados. Mantén el cobro protegido desactivado, no uses
> Docker ni modifiques la base real sin autorización. Instala la APK y limpia
> solo los datos locales autorizados después de completar y validar el cambio
> de sesión.

## Cambio de sesión sin reiniciar — pendiente

- El usuario pidió cerrar sesión y abrir otra sin cerrar la app y eligió el
  aislamiento completo, sin recarga interna. La protección actual exige
  reiniciar; **no se ha eliminado ni implementado aún el cambio solicitado**.
- No basta con limpiar `AccountStorage`: `DatabaseHelper.instance` y
  `PreferencesService()` son compartidos por procesos asíncronos. Por ejemplo,
  `ProductRepository.getAll` puede esperar la red antes de consultar la base;
  si se reutilizaran esos objetos para otra cuenta, una operación anterior
  podría acceder al nuevo ámbito. Hay que vincular las operaciones y servicios
  al ámbito de origen, invalidarlos al salir y probar también cambios entre
  usuarios del mismo negocio, sincronizaciones en curso y cierre fallido.
- Avance parcial: la actualización explícita de productos comprueba la sesión
  original después de la descarga; la lectura con promociones atómicas también
  la verifica tras consultar conectividad, sincronizar y leer. Antes devolvían
  resultados con otro ámbito en los dos escenarios de regresión añadidos.
  Pasaron `test\product_stock_sync_test.dart` y
  `test\owner_promo_download_test.dart`, además de análisis Dart de sus archivos.
  Estas guardas no cubren todos los módulos ni habilitan el cambio de cuenta.
- La sincronización solicitada al cerrar sesión ahora espera un ciclo ya en
  ejecución en lugar de regresar inmediatamente. El cierre administrativo
  limita esa espera a 12 segundos y conserva los datos locales si falla o se
  agota el tiempo. La prueba nueva reproduce una sincronización pausada y
  comprobó que la segunda solicitud espera; pasaron
  `test\provider_business_sync_test.dart` y
  `test\owner_sale_stock_rejection_sync_test.dart`, y el análisis Dart de
  los archivos afectados. Esto todavía no implementa el cambio de cuenta.
- Las operaciones administrativas de mesas/comandas ahora comprueban cuenta,
  billar y generación al continuar lecturas y escrituras. Se probaron un
  cambio de usuario durante una actualización bloqueada y otro durante la
  consulta del siguiente identificador, ambos dentro del mismo negocio.
  Pasaron `test\table_sync_conflict_test.dart` y
  `test\staff_access_flow_test.dart`, además de análisis Dart. Falta aislar
  los demás repositorios y servicios antes de habilitar la transición.
- En el registro y anulación de ventas se verifica también la generación del
  ámbito, por lo que cambiar de negocio y regresar al mismo mientras una
  transacción espera no permite completarla con el ámbito anterior. Si el
  cambio ocurre después de confirmar, se advierte que la operación ya quedó
  guardada antes de volver a intentarla. Pasó
  `test\reports_business_scope_test.dart` y el análisis Dart; la prueba usa
  repositorios simulados y registra avisos esperados de Supabase sin inicializar.
  Se usó un directorio de compilación aislado por una prueba concurrente que
  bloqueaba SQLite; no se detuvieron procesos ajenos.
- La misma verificación de generación se extendió en `SalesRepository` a
  pedidos, apertura y liberación de mesas, lectura de mesas y conflictos,
  creación de mesas y consulta de reservas. La prueba simula una operación
  pausada mientras el ámbito cambia de A a B y vuelve a A; rechaza ventas,
  anulaciones, pedidos, aperturas y consultas anteriores. Pasaron juntas las
  pruebas de alcance de informes/ventas y conflictos de mesas.
- La anulación administrativa de compras captura la sesión original y agrupa
  stock, kardex y marcas de anulación en una transacción local. Si cambia la
  sesión o falla un movimiento, revierte todo; si ya confirmó, advierte antes
  de reintentar. No se habilitó la anulación al personal. La prueba
  `test\provider_business_sync_test.dart` verificó ambos rechazos y la
  anulación normal; el análisis Dart pasó.
- Continuación: las consultas locales de proveedores, sus relaciones,
  historial y detalle de compras capturan y verifican la sesión original,
  también al terminar la lectura. La regresión en
  `test\provider_business_sync_test.dart` pausó la base y cambió A→B→A:
  las cinco consultas anteriores se rechazan. Falló antes de las guardas y
  pasó después; el análisis Dart no encontró incidencias.
- El historial manual de partidas rechaza resultados si cambia la sesión
  mientras se obtiene la base o se espera una consulta, incluso al volver a
  iniciar la misma cuenta. La descarga de jugadores conserva el token y ámbito
  originales y protege su inserción en caché; las respuestas anteriores no se
  aplican a la sesión nueva. Pasaron `test\manual_match_sync_test.dart` y
  `test\player_manual_cache_test.dart` y el análisis Dart correspondiente.
  La última prueba incluye uso de caché sin red y registra el error simulado
  de conexión esperado.
- Las operaciones pendientes de `PlayerRepository` y la marca del jugador en
  el ciclo general de sincronización indicadas en la versión anterior se
  abordaron el 24/12/2026; ver las pruebas y límites en «Reanudación vigente».
  Siguen pendientes otras rutas, incluidos informes y juegos, y coordinar la
  desactivación y reactivación de SQLite, preferencias, tareas y pantallas.
  No retirar la exigencia de reinicio hasta validar la transición completa;
  no repetir las pruebas aprobadas salvo que cambie código del que dependan.
- Durante este trabajo aparecieron cambios concurrentes en la pantalla de
  inicio de sesión, `pubspec.yaml` y `assets/login_backgrounds/`; el usuario
  autorizó conservarlos e integrarlos. No sobrescribirlos.
- Se autorizó instalar la APK actualizada y borrar los datos locales de la app
  en ambos teléfonos de prueba para comenzar desde cero. Ambos se conectaron,
  pero **no se instaló ni se borró nada**: el usuario pidió completar primero
  el cambio de sesión. La compilación previa falló por archivos generados de
  solo lectura; se quitó ese atributo únicamente a los recursos generados de
  `build\app\intermediates\flutter\debug\flutter_assets`. No usar la APK
  anterior como si contuviera la corrección. Mantener el cobro protegido
  desactivado.

## Reinicio autorizado de datos y avance local — 23/12/2026

- Con autorización expresa se vaciaron las 49 tablas públicas del proyecto
  real, conservando su estructura y reiniciando sus secuencias. Se utilizó
  `RESTRICT`, sin `CASCADE`. La verificación posterior confirmó 49 tablas y
  cero filas públicas; permanecieron 13 usuarios de autenticación, 3 buckets
  y 13 objetos de Storage. Las cuentas deberán volver a configurar sus
  negocios. Los dispositivos pueden conservar datos y colas locales anteriores:
  no se ha verificado su efecto al reconectar.
- Antes del vaciado se guardó un respaldo SQL local con 126 filas para el
  esquema existente. No incluye esquema, autenticación ni Storage y no se ha
  probado su restauración. No se usó Docker ni se desplegó código SQL nuevo.
- La revisión manual de ventas `PST04` ya tiene pantalla y reencolado explícito
  con nuevo UUID, sin descuento automático de stock. La venta y el descuento
  del propietario siguen sin ser atómicos; mantener desactivado el cobro
  protegido hasta completar y validar la coordinación.
- Se aisló el borrador conflictivo de mesas/comandas y se vinculó su revisión
  y recuperación con el servicio y responsable correspondientes. El catálogo
  del encargado ya era accesible mediante el permiso alternativo de Venta
  rápida; no se cambiaron permisos ni se comprobó el despliegue en producción.
  Pasaron `test\staff_access_flow_test.dart` con valores normales y con
  `STAFF_TABLE_GLOBAL_STOCK` y `STAFF_TABLE_RESERVED_CHECKOUT` activados;
  el análisis estático de los tres archivos modificados no mostró incidencias.
- Continuar sin repetir pruebas aprobadas: resolver la venta y descuento
  atómicos con compatibilidad para ventas pendientes antiguas, y comprobar
  de forma segura las colas locales antes de reconectar dispositivos. No se
  instaló APK ni se hizo commit o push de estos cambios.

## Continuación: ventas offline rechazadas por stock

- En esa etapa, en Supabase real solo se consultaron permisos y definiciones; no se hizo
  ninguna escritura ni despliegue. La consulta confirma que `authenticated`
  conserva `INSERT`, `UPDATE`, `DELETE` y `SELECT` en `products`,
  `billiard_tables`, `personal_customer_accounts`, `promo_items`,
  `sales_history`, `sale_details` e `inventory_movements`. Las tablas internas
  de reservas y consumos de personal no tienen esos permisos directos. Esto
  mantiene abiertas rutas heredadas y confirma que no basta con proteger una
  única RPC; no se modificaron permisos porque hacerlo sin migración compatible
  rompería clientes existentes.
- La sincronización local del propietario ahora conserva una venta rechazada
  con `PST04` para revisión manual: guarda el código y mensaje junto al UUID y
  payload originales del outbox, deja la venta pendiente sin cambiarla, y
  bloquea su reintento desde la ruta de sincronización. Se elevó SQLite de 69
  a 70 con migración que conserva las colas previas. Esto **no** hace atómica
  la escritura de venta y stock, no permite todavía resolver/reintentar la
  revisión desde una pantalla y no coordina las subidas directas de productos.
- Pasaron `flutter test --no-pub
  test\owner_sale_stock_rejection_sync_test.dart
  test\owner_transaction_manual_review_test.dart` y la prueba dirigida
  `test\staff_table_service_outbox_test.dart`. La integración simula `PST04`,
  comprueba que no se borra ni marca sincronizada la venta y que no se vuelve
  a invocar la RPC; la prueba SQLite migra una cola de versión 69 y verifica
  que payload y solicitud quedan protegidos de reintentos. No son pruebas de
  concurrencia ni de la base real.
- `flutter test --no-pub test\sale_business_sync_test.dart` terminó con una
  aserción de flujo de caja: esperaba `creditPurchases = 0` y obtuvo `250`.
  Esa ruta no fue modificada en este cambio; queda pendiente confirmar el
  resultado sobre el baseline antes de atribuirlo o corregirlo.
- Siguiente: diseñar una operación atómica e idempotente para las ventas del
  propietario y el ajuste de stock, cubriendo productos compuestos,
  promociones, anulaciones y reservas; decidir cómo aplicar una revisión
  manual con nueva solicitud sin perder la venta; y definir una migración
  compatible que cierre las escrituras directas solo después de actualizar
  clientes. Corregir también el merge local/remoto de servicios conflictivos.
  Mantener el cobro protegido apagado y no escribir ni desplegar en Supabase
  sin autorización explícita.

## Diagnóstico de coordinación — 23/12/2026

- Se publicó el corte `90e55dd` en `origin/master`, incluyendo las imágenes
  de escritorio autorizadas. `.vscode/settings.json` y `supabase/.temp/` se
  conservaron fuera del commit. No se instaló APK.
- Una nueva consulta de solo lectura al Supabase real verificó que el consumo
  `staff_table_add_consumption` concedido no llama directamente al bloqueo
  global ni a `staff_stock_assert_change`; el SQL local preparado difiere y
  no se ha desplegado. La revisión también confirmó la coordinación ya
  documentada de Cuenta personal y Venta rápida en sus envolturas protegidas.
- Las rutas heredadas de propietario suben `billiard_tables`,
  `personal_customer_accounts` y `products` directamente. Sus triggers reales
  observados no llaman directamente al bloqueo global ni a los validadores de
  reservas. `resolve_product_stock_conflict` tampoco los llama directamente.
  La venta de propietario `sync_owner_sale` guarda la venta por separado de la
  sincronización del producto: coordinar solo una de esas escrituras no hace
  atómica la operación.
- `record_staff_sale` modifica productos y está concedida a `authenticated`;
  su definición no toma directamente el bloqueo global. Algunas envolturas
  protegidas pueden llamar funciones internas mientras ya mantienen el
  bloqueo; por ello una búsqueda textual no demuestra por sí sola el
  comportamiento completo de todas las llamadas. Revisar también el acceso
  directo y el orden de bloqueos antes de cambiar concesiones.
- Decisiones del usuario: si una venta del administrador ya realizada offline
  queda sin stock al sincronizar, conservarla para revisión manual sin
  modificar reservas ajenas; si una apertura en conflicto tiene un consumo
  offline sin stock, conservarlo en el teléfono para revisión sin confirmarlo
  como reserva. No borrar ventas ni consumos.
- El SQL experimental ahora valida el stock al agregar consumo tanto en
  `active` como en `conflict`; conserva la regla existente para consumos
  tardíos de servicios cerrados y la configuración de stock negativo.
  La comprobación adquiere el bloqueo del negocio antes de bloquear el servicio,
  para mantener el orden de bloqueos de las escrituras de reservas.
  Cuando corresponde `PST04`, el cliente ya guarda el consumo como rechazado
  y no lo reintenta automáticamente. El script sigue **NO DESPLEGAR**.
- Validación dirigida de este cambio: `node --test
  test/staff_global_stock_test.cjs` pasó con PostgreSQL local PGlite; el caso
  nuevo primero falló antes de corregir el SQL. Verifica rechazo sin insertar
  reserva, éxito con stock e idempotencia del consumo ya confirmado.
  `flutter test --no-pub test/staff_table_service_sync_test.dart` pasó:
  verifica que el rechazo de una apertura en conflicto persista en el teléfono
  y no se reintente. `dart analyze` de esa prueba pasó. Son pruebas locales,
  no prueban concurrencia en la base real.
- Pendiente importante de interfaz: `StaffTableAdminAdapter._merge` puede
  combinar consumos del borrador local en conflicto con los de otro servicio
  visible en la misma mesa. La revisión de un rechazo prioriza
  `_pending_service_id`, pero la presentación puede mezclar ambos consumos.
  Antes de habilitar el cambio, corregir y probar la separación y recuperación
  del borrador propio, sin mezclarlo ni modificar el servicio de otro actor.
- Después del commit `90e55dd`, los cambios de este diagnóstico y del SQL
  experimental quedan locales, sin otro commit: `AVANCE_AISLAMIENTO.md`,
  `supabase/staff_global_stock_table_partial.sql`,
  `test/staff_global_stock_test.cjs` y
  `test/staff_table_service_sync_test.dart`. Preservarlos al continuar.
- Falta diseñar e implementar la coordinación de ventas offline del
  propietario y las demás escrituras, sin perder ventas ni auditoría. Mantener
  el cobro protegido apagado. No se escribió ni desplegó nada en Supabase ni
  se usó Docker.

## Guía para continuar sin repetir — 23/12/2026

> Guía histórica de la fase de reservas. Para el trabajo actual, sus
> prioridades, autorizaciones y mensaje de continuación quedan sustituidos
> por «Reanudación vigente» al principio de este documento.

1. Leer primero el diagnóstico anterior, este punto y el siguiente. Revisar `git status --short --branch`
   y el diff antes de editar. El corte parte de `2253db2` en `master`; consultar
   `git log` y el estado del remoto para identificar la revisión más reciente.
   No descartar ni sobrescribir cambios locales.
2. Archivos del avance:
   `AVANCE_AISLAMIENTO.md`, `README.md`,
   `lib/features/sales/data/repositories/staff_table_admin_adapter.dart`,
   `lib/features/sales/data/repositories/staff_table_checkout_outbox.dart`,
   `lib/features/sales/presentation/pages/billiard_tables_page.dart`,
   `test/staff_access_flow_test.dart` y
   `test/staff_table_checkout_outbox_test.dart`. Por decisión del usuario se
   guardan también las 16 imágenes originales de `assets/desktop_icons/` en el
   repositorio para uso futuro; todavía no se integran en la app ni se incluyen
   en la APK. Los cambios ajenos de `.vscode/settings.json` y `supabase/.temp/`
   deben conservarse localmente sin incluirlos en este commit.
3. No repetir las pruebas visuales ya aprobadas: tamaño y apariencia de las
   tarjetas comparadas, ni la lectura de `Prueba` con 16 disponibles ya
   observada. No reinstalar APK para repetirlas. Las correcciones locales
   posteriores aún no están en los teléfonos; su validación física específica
   sigue pendiente. La instalación ya fue autorizada, pero debe esperar al
   cambio de sesión, conforme a «Reanudación vigente».
4. Ya pasaron `dart analyze` sobre los cinco archivos Dart modificados,
   `dart format --output=none --set-exit-if-changed` sobre esos archivos y
   estas pruebas simuladas:

   ```powershell
   flutter test --no-pub --dart-define=STAFF_TABLE_GLOBAL_STOCK=true --dart-define=STAFF_TABLE_RESERVED_CHECKOUT=true test\staff_access_flow_test.dart test\staff_table_checkout_outbox_test.dart test\staff_table_checkout_snapshot_repository_test.dart
   flutter test --no-pub test\staff_access_flow_test.dart
   ```

   No repetirlas por rutina; ejecutar solo las pruebas afectadas por cambios
   nuevos. Estos resultados no sustituyen la validación real de concurrencia,
   promociones o presentaciones.
5. Continuar con la coordinación integral de reservas: estudiar las escrituras
   heredadas del propietario y el consumo de personal, compararlas con las
   definiciones efectivas antes de preparar cambios y comprobar que todas las
   rutas relevantes compartan la coordinación. El catálogo y la integración
   local de cobro ya existen; no volver a implementarlos desde cero.
6. Usar Supabase/PostgreSQL real, **sin Docker**. Las consultas de lectura no
   sustituyen las pruebas de concurrencia. No desplegar SQL, escribir datos,
   modificar permisos ni realizar cobros sin autorización explícita.
   La instalación autorizada sigue las condiciones de «Reanudación vigente».
   Mantener `STAFF_TABLE_RESERVED_CHECKOUT` apagado; el cobro todavía no está
   listo para producción.
7. El archivo `initial_setup_page.dart` aparece etiquetado en la conversación,
   pero no forma parte de esta tarea: no modificarlo ni ejecutar sus pruebas
   salvo una petición concreta.

Para el mensaje actualizado, consultar «Reanudación vigente».

## Punto de reanudación: catálogo y cobro protegido en preparación

- El avance de esta sección parte de `2253db2` y no se ha instalado en los
  teléfonos. Consultar el commit y el estado del remoto antes de continuar.
  Conservar los cambios ajenos del árbol.
- Una consulta autenticada de solo lectura confirmó para el Encargado de
  prueba Venta rápida, cobro y vista de todas las mesas/comandas, pero no
  consumo en esos módulos. No se modificaron sus permisos.
- La pantalla original ahora carga el catálogo si tiene permiso de consumo o
  de Venta rápida. Sin consumo, muestra las tarjetas y sus controles
  deshabilitados, incluido el toque. Si no tiene ninguno, informa que el
  catálogo no está disponible por permisos.
- Se integró localmente el cobro de personal con instantánea autoritativa,
  pago suficiente, confirmación en línea y solicitud persistente recuperable
  con el mismo UUID. La bandera `STAFF_TABLE_RESERVED_CHECKOUT` está apagada
  por defecto; no habilitarla en producción. La recuperación pendiente
  bloquea cambios locales del servicio y no borra una cuenta reabierta.
  Los rechazos definitivos, incluido `PST04`, descartan solo solicitudes sin
  comprobante ni venta aplicada.
- La última revisión remota de solo lectura confirmó que
  `staff_table_checkout_reserved` aún no existe y `staff_table_checkout`
  no está concedida a `authenticated`. La función
  `staff_table_checkout_snapshot` sí está concedida.
  `staff_table_add_consumption` concedida todavía no comparte el bloqueo
  global ni llama a `staff_stock_assert_change`. Los SQL de preparación de
  Mesas siguen marcados para no desplegar.
- Aclaración: Cuenta personal **sí** coordina las rutas comprobadas:
  `staff_personal_save_versioned` delega en `staff_personal_save_account`,
  que llama a `staff_stock_assert_change`;
  `staff_personal_checkout_versioned` delega en
  `staff_personal_checkout_reserved`, que llama a
  `staff_stock_assert_reserved_checkout`. Esto no cubre las escrituras
  heredadas del propietario, que aún deben coordinarse.
- Validación local simulada: análisis Dart sin errores y tres pruebas Flutter
  focalizadas con ambos pilotos activados, incluida respuesta perdida,
  recuperación idempotente, rechazo `PST04` y protección del servicio reabierto.
  También pasó el flujo de personal con los pilotos apagados. Se corrigió una
  actualización del catálogo que podía ocultar prematuramente el aviso de
  error antes de completar la carga. Estas pruebas no demuestran concurrencia
  real ni validan promociones o presentaciones en el cobro.
  La consulta remota adicional de solo lectura falló por transporte; no se
  hicieron cambios en la base ni se usó Docker.
- Sigue pendiente completar y revisar la coordinación de todas las escrituras
  relevantes, probar productos, promociones y presentaciones, y verificar
  concurrencia real antes de habilitar el cobro. Solicitar autorización
  explícita antes de desplegar SQL o escribir en la base real y antes de
  instalar APK. No cobrar ni modificar cuentas reales sin autorización.
- Para retomar: **«Continúa desde el Punto de reanudación de
  AVANCE_AISLAMIENTO.md; revisa el árbol y no repitas las pruebas visuales
  aprobadas ni habilites el cobro o modifiques la base real sin autorización»**.

## Punto anterior: stock global y tarjetas (histórico)

Las observaciones y tareas pendientes de esta sección describen el estado
anterior; el punto de reanudación superior contiene la situación actual.

- Base de trabajo: commit `fe3246e`. Se implementó localmente la consulta de
  disponibilidad global para Mesas y Comandas de personal, con la RPC existente
  `staff_stock_context_snapshot`. La bandera `STAFF_TABLE_GLOBAL_STOCK` está
  desactivada por defecto. No se cambiaron permisos ni datos remotos.
- Se excluye la reserva del servicio actual en la instantánea del servidor y
  se descuentan sus consumos locales una sola vez. Las presentaciones y
  promociones usan sus requisitos de productos base. La actualización manual
  no se ejecuta durante una apertura o consumo en curso.
- Sin conexión se muestra la última instantánea confirmada para el mismo actor,
  negocio y contexto, con aviso. Si no existe, o la apertura está pendiente
  de confirmación, se muestra `SIN DATO` y se mantienen los consumos offline;
  la sincronización debe validarlos. La caché requiere la migración local
  SQLite 68 a 69.
- Venta rápida conserva la reserva temporal de 15 minutos. Los cuatro módulos
  comparten la geometría y el componente de tarjetas; se conservan permisos y
  reglas particulares. El código aún no se ha validado en los teléfonos.
- Validación local: análisis Dart sin errores; 16 pruebas focalizadas con el
  piloto activado y 2 con el piloto desactivado; además pasó la prueba del
  flujo de personal con apertura pendiente y actualización concurrente. Se
  confirmó en Supabase real, mediante consulta de solo lectura, la existencia
  de la RPC y su concesión a `authenticated`. No se usó Docker.
- Se compiló la APK debug piloto con `STAFF_PILOT_ENABLED=true`,
  `STAFF_QUICK_SALE_GLOBAL_RESERVATIONS=true` y
  `STAFF_TABLE_GLOBAL_STOCK=true`. Archivo
  `build/app/outputs/flutter-apk/app-debug.apk`, SHA-256
  `9C528C2F3E22C8734A701C4035F9F88443CA00BF764DB23B7E9EB0682F327E2D`.
  La compilación advirtió sobre futuras incompatibilidades de Gradle, AGP y
  Kotlin; no se actualizaron dependencias.
- Tras autorización, se actualizó A60L con `adb install -r`, sin desinstalar;
  la huella instalada coincide con la APK piloto y se abrió la app. La APK
  migra la base local a la versión 69 al abrirla. El usuario entró como Mesero
  en Mesa 9 y confirmó que `Prueba` muestra 16 disponibles, sin agregar
  consumo ni cobrar. No se verificó directamente la versión de SQLite.
  También confirmó que las tarjetas comparadas en Mesas, Comandas y Cuenta
  personal se ven iguales.
- Tras autorización se actualizó también M2004J19C sin desinstalar; la huella
  instalada coincide con la APK piloto y se abrió la app. No se verificó
  directamente la versión de SQLite. Como Encargado el usuario confirmó que
  `Prueba` muestra la misma disponibilidad en Venta rápida y Cuenta personal;
  en Mesas y Comandas el catálogo aparece vacío y no hay botón de cobro.
- Revisión de código: la pantalla original para personal oculta el botón de
  cobro incondicionalmente, incluso si la cuenta tiene permiso de cobrar. El
  cobro de personal existe en una pantalla separada, pero no está conectado
  a esa ruta original. No se debe conectar el cobro de administrador sin las
  protecciones de personal.
- El catálogo de Mesas/Comandas se carga solamente con permiso de anotar
  consumos; sin ese permiso deja el área vacía y sin explicación. La plantilla
  predeterminada de Encargado incluye cobro y vista de todas las mesas, pero no
  consumo. Falta confirmar los permisos efectivos de esta cuenta concreta;
  las plantillas no prueban qué permisos tiene. No se cambiaron permisos.
- Revisión adicional de ambos puntos: el catálogo también puede cargarse con
  permiso de Venta rápida mediante la RPC existente, pero la pantalla debe
  mantener bloqueados tanto los botones como el toque de la tarjeta si falta
  permiso de consumo. La autorización y el cálculo de stock deben respetar el
  contexto y los permisos efectivos; no se ha implementado este cambio.
- El cobro de personal ya prepara una instantánea del servidor y una solicitud
  persistente recuperable, y admite una mesa solo con tiempo si su total es
  positivo. Sin embargo, el emisor actual llama a `staff_table_checkout`, no
  a la envoltura experimental `staff_table_checkout_reserved`, que coordina
  las reservas globales y no está habilitada para la aplicación. No basta con
  mostrar el botón: antes hay que verificar la ruta remota y completar esa
  coordinación, sin cobrar ni desplegar SQL por esta revisión. La confirmación
  debe ser en línea y un cobro incierto debe conservarse para recuperación.
- Siguiente paso: integrar de forma segura el cobro autorizado y su recuperación
  en la pantalla original; revisar cómo mostrar el catálogo sin conceder la
  acción de consumir. Verificar los permisos efectivos antes de atribuirles el
  catálogo vacío. No cobrar ni modificar servicios reales sin autorización.
- Hay cambios ajenos preexistentes en `.vscode/settings.json`,
  `assets/desktop_icons/` y `supabase/.temp/`; no incluirlos en el commit.

## Validación de reserva de Venta rápida en M2004J19C

- El usuario eligió conservar la reserva temporal del carrito de Venta rápida
  después de comparar ese comportamiento con validar existencias solo al cobrar.
  No se modificaron permisos ni código.
- Se abrieron inicialmente las aplicaciones en ambos teléfonos sin reinstalar.
  En M2004J19C el usuario entró a Venta rápida como Encargado.
- Después, a solicitud y con autorización del usuario, se actualizó A60L con
  `adb install -r`, sin desinstalar. Su APK instalado coincide con el SHA-256
  `F7986AC75BC3DBDE712E3F8A092002926E730E5935E4F527171E36B8B35627DD`;
  la app se abrió. Falta que el usuario confirme la pantalla e ingrese como el
  Mesero que ya consultó la cuenta de prueba.
- Producto `Prueba`: la pantalla mostraba 16 disponibles y el carrito vacío.
  Con autorización se agregó una pieza: el usuario observó 1 en carrito, 15
  disponibles, ningún aviso y COBRAR habilitado, indicador de confirmación de
  la app. No se pulsó COBRAR.
- Con autorización se retiró la pieza: desapareció COBRAR y el usuario observó
  16 disponibles, sin aviso. Una consulta remota de solo lectura posterior
  encontró una coincidencia activa llamada `Prueba`, stock físico 20 y ninguna
  reserva activa de Venta rápida para ese producto. No se verificó la reserva
  directamente en el servidor mientras la pieza estaba en el carrito.
- Se intentó consultar el desglose de reservas por módulo, pero la cuenta de
  consulta recibió `permission denied` en `staff_stock_reservation_lines`.
  No se alteraron concesiones ni datos para resolverlo.
- Ya con A60L actualizado, el usuario consultó la cuenta personal de prueba:
  muestra 4 unidades de `Prueba` en consumo y 16 disponibles, sin aviso. Una
  consulta remota de solo lectura confirmó una cuenta con 4 unidades del mismo
  producto. Esto coincide con las 20 unidades físicas y las 16 disponibles;
  no se agregaron ni modificaron consumos en Cuenta personal.
- Una consulta directa y de solo lectura encontró cero unidades de ese producto
  en mesas ocupadas de propietario y servicios de personal activos o en
  conflicto. Por tanto, este caso no valida todavía cómo se refleja un consumo
  nuevo de mesa o comanda. No se creó ninguno.
- Para preparar esa validación el usuario abrió Mesa 9 de prueba como Mesero:
  no tenía unidades de `Prueba`, pero la tarjeta mostraba 20 disponibles en
  lugar de las 16 observadas en Venta rápida y Cuenta personal. No se agregó
  consumo a la mesa. El código de la ruta de personal calcula el catálogo
  con reservas vacías y después resta solo el consumo de la mesa; por tanto,
  no incorpora las 4 unidades de Cuenta personal en esa visualización.
  El usuario autorizó corregirlo. Sin conexión eligió mostrar la última
  disponibilidad global confirmada con aviso de posible desactualización,
  manteniendo los consumos offline. La corrección se implementó después de esta
  observación; ver el punto de reanudación actualizado. No modificar permisos
  ni concluir que la comprobación del servidor al agregar falle o funcione sin
  probarla.
- Corrección de la indicación previa: un consumo de personal confirmado en
  mesa no se puede retirar desde la pantalla. No se agregó ninguno a Mesa 9;
  no proponer una prueba suponiendo que puede deshacerse de esa manera.

## Ajuste visual final de Venta rápida

- En la revisión `ef76020`, el usuario confirmó que los botones aparecían solo
  en Venta rápida y que reducían el área visible de la imagen. La causa en
  Cuenta personal era que la tarjeta ocultaba los controles al no tener permiso
  de consumo. La corrección conserva los botones visibles pero desactivados si
  falta ese permiso, y los superpone sobre la imagen para no reducir sus
  dimensiones.
- Pasaron `flutter test --no-pub test/product_sale_card_test.dart
  test/staff_quick_sale_page_test.dart test/personal_account_stock_display_test.dart`
  (12 pruebas). Se verifican las dimensiones de cuadrícula, la igualdad del
  área de imagen con y sin controles, los permisos y el ajuste de cantidad en
  Venta rápida. No se confirmó ni ejecutó ningún cobro.
- Se compiló otra APK debug con los flags de piloto y reservas globales
  activados solo en esta compilación. Ruta:
  `build/app/outputs/flutter-apk/app-debug.apk`; SHA-256:
  `F7986AC75BC3DBDE712E3F8A092002926E730E5935E4F527171E36B8B35627DD`.
- Tras autorización, esta revisión se instaló solo en M2004J19C y el SHA-256
  instalado coincide. El usuario confirmó que la imagen conserva el tamaño
  esperado y que los controles de Cuenta personal aparecen deshabilitados. Eso
  respeta el permiso de consumo; no se cambió ningún permiso, no se agregó
  producto ni se cobró. En ese momento A60L aún no se había actualizado; ver
  la validación posterior al inicio.

## Punto de reanudación anterior (histórico)

- Base publicada: `cc4441d` (`master`, sincronizada con `origin/master`).
  La implementación visual está en `3dfba97`.
- Validación ya completada: las 12 pruebas de
  `flutter test --no-pub test/product_sale_card_test.dart
  test/staff_quick_sale_page_test.dart test/personal_account_stock_display_test.dart`
  pasaron. No repetirlas ni reinstalar la APK si no cambia el código.
- En M2004J19C está instalada la APK con SHA-256
  `F7986AC75BC3DBDE712E3F8A092002926E730E5935E4F527171E36B8B35627DD`.
  El usuario confirmó la imagen con el tamaño esperado y eligió mantener los
  permisos actuales; Cuenta personal muestra los controles deshabilitados por
  falta de permiso de consumo. No modificar permisos sin nueva autorización.
- Hasta este punto histórico no se había actualizado A60L; ver la validación
  más reciente al inicio para su actualización autorizada.
- `lib/features/config/presentation/pages/initial_setup_page.dart` fue señalado
  en la solicitud, pero no tiene cambios pendientes ni forma parte de la fase
  visual validada. Si el siguiente trabajo es sobre esa pantalla, primero
  precisar el comportamiento esperado y probar únicamente lo que se cambie.
- Para retomar sin repetir: **“Continúa desde el Punto de reanudación de
  AVANCE_AISLAMIENTO.md y el commit más reciente. No repitas las pruebas
  visuales aprobadas ni reinstales la APK si no cambió ese código. Conserva
  los permisos actuales; revisa primero el estado del árbol. Si mi tarea sigue
  siendo `initial_setup_page.dart`, ejecuta solo las pruebas focalizadas de esa
  pantalla.”**

## Continuación: cableado de Venta rápida integrada

- La pantalla principal `QuickSalePage(staffIntegration: true)` ya usa el estado
  del controlador para deshabilitar COBRAR mientras la reserva global no esté
  confirmada, el controlador esté ocupado o exista una venta pendiente. Un
  carrito provisional muestra el error y ofrece reintentar la reserva.
- Si se pierde la respuesta de un cobro, la pantalla conserva el carrito
  bloqueado y ofrece RECUPERAR; la recuperación reutiliza la solicitud pendiente
  y no inicia otro cobro.
- Se añadió cobertura de widget a la pantalla integrada para el bloqueo y el
  reintento de la reserva; la prueba de respuesta perdida ahora recorre el RPC
  de checkout reservado y confirma que la recuperación repite la misma solicitud
  después de que el primer cobro ya liberó la reserva.
- Verificación local: análisis Dart sin problemas; pasaron las pruebas de
  `staff_quick_sale_page_test.dart`, `staff_quick_sale_outbox_test.dart`,
  `staff_sale_cache_test.dart`, `staff_quick_sale_stock_checkout_test.cjs` y
  `staff_global_stock_test.cjs`; formato y `git diff --check` sin cambios
  pendientes.
- La bandera `STAFF_QUICK_SALE_GLOBAL_RESERVATIONS` conserva su valor
  predeterminado `false`; se compiló un APK separado con el flag activado, sin
  instalarlo. No se modificó la cuenta ni la propuesta remota.
- **Entorno acordado para validar SQL:** usar directamente el proyecto Supabase
  compartido que el usuario emplea para pruebas. Aunque el proyecto aparece
  etiquetado como `production`, el usuario confirmó que aún no contiene datos
  de operación real y autorizó usar datos ficticios. Docker no es requisito;
  solo se había considerado como alternativa para una prueba aislada de
  concurrencia.
- **Comparación de solo lectura en el proyecto compartido (PostgreSQL 17.11):**
  la tabla de reservas, sus seis columnas, RLS e índice ya existen; no tiene
  filas ni políticas. Los cuerpos de las funciones existentes en
  `staff_global_stock_partial.sql` coinciden con los instalados; `anon` y
  `PUBLIC` no pueden ejecutarlas. `staff_quick_sale_stock_reserve` permite
  `authenticated`; al inicio la RPC nueva `staff_quick_sale_checkout_reserved`
  no existía. `record_staff_sale` permite `authenticated`, no `anon`/`PUBLIC`.
- **Pruebas temporales en PostgreSQL real:** en dos transacciones autorizadas
  se creó temporalmente la RPC y sus permisos. La primera verificó el rechazo
  `PST01` de una reserva vencida; la segunda probó la repetición idempotente de
  una venta ya completada sin reserva, usando membresía y venta ficticias. Las
  dos terminaron con `ROLLBACK`; consultas posteriores confirmaron que la RPC,
  membresía, venta, solicitud y reserva de prueba no quedaron en la base.
  Ninguna prueba alteró productos, existencias ni cuentas.
- **Instalación persistente autorizada:** se aplicó solo
  `staff_quick_sale_checkout_reserved`, sin volver a ejecutar el archivo SQL
  completo ni modificar las funciones existentes. La verificación posterior
  confirmó que el cuerpo coincide con el local, es `SECURITY DEFINER`, usa
  `search_path=pg_catalog, public, pg_temp`, concede `EXECUTE` a
  `authenticated` y lo niega a `anon` y `PUBLIC`. No quedaron filas de prueba.
- **Checkout completo autorizado en PostgreSQL real:** dentro de una única
  transacción se creó un negocio, membresía y producto sintéticos; se reservó
  una unidad, se cobró y se repitió la misma solicitud. El reintento devolvió
  el mismo ID de venta; dentro de la transacción se verificaron stock 9 (desde
  10), una venta, detalle, movimiento, auditoría y vínculo de producto, y la
  liberación de la reserva. Se ejecutó `ROLLBACK` y una consulta posterior
  confirmó cero filas sintéticas en negocio, registro de identidad, membresía,
  producto, venta, detalle, movimiento, auditoría, solicitud, vínculo y
  reserva. La RPC instalada permanece presente.
- El usuario aceptó los saltos de secuencia del checkout revertido. Avanzaron
  las secuencias de ventas, detalles, movimientos y auditoría; el producto usó
  un ID explícito para no consumir la secuencia de productos. No se cambiaron
  filas preexistentes ni cuentas/productos de operación.
- **Observación independiente del esquema:** el `DEFAULT` remoto de
  `billar_settings.primary_color` (`4293789907`) excede el rango de `integer`
  y hace fallar una inserción que lo omita (`22003`). El fixture indicó un
  color firmado válido; no se modificó ese `DEFAULT` ni el esquema.
- **APK debug de prueba compilado con autorización:** se usaron
  `--dart-define=STAFF_PILOT_ENABLED=true` y
  `--dart-define=STAFF_QUICK_SALE_GLOBAL_RESERVATIONS=true`, junto con la
  configuración local `.env`. El APK quedó en
  `build/app/outputs/flutter-apk/app-debug.apk`. Tras autorización, se instaló
  como actualización en **M2004J19C** (`adb install -r`); el SHA-256 del APK
  instalado coincide con el generado. No se instaló en A60L ni se ejecutaron
  ventas. El usuario reportó que Venta rápida no está habilitada para Mesero,
  lo cual respeta la separación de roles: esa venta inmediata corresponde a
  Cajero/Encargado. No se alteraron permisos para forzar la prueba. El valor
  predeterminado del flag en el código sigue siendo `false`.
- Para compilar fue necesario asignar desde `android/build.gradle.kts` el
  `namespace` que declara el manifiesto del módulo legado
  `blue_thermal_printer`. También se quitaron atributos de solo lectura
  únicamente a assets Flutter generados dentro de `build/`. Se mantienen los
  avisos existentes de Gradle 8.14, AGP 8.11.1 y Kotlin 2.2.20; no se
  actualizaron dependencias.
- La instalación de la RPC no habilita por sí sola la ruta de Venta rápida.
- **Consulta remota de solo lectura de membresías:** en el negocio compartido
  hay seis membresías activas `manager`, dos con `quick_sale`, y una membresía
  `admin` sin ese módulo. No se consultaron nombres, correos ni IDs de usuario;
  tampoco se cambió ningún permiso. Así que no es necesario habilitar Venta
  rápida a Mesero para continuar.
- **Ruta que realmente se debe probar:** el acceso normal de propietario usa
  `QuickSalePage()` y no instancia el controlador de reservas de personal.
  `StaffRouteGate` entrega `QuickSalePage(staffIntegration: true)` y exige
  `account_type=staff`, rol `manager` y el módulo permitido. Por eso una cuenta
  Admin/propietario, aunque tenga acceso general, no valida este flag. Se debe
  usar una de las dos membresías Encargado/`manager` con `quick_sale`.
- **Ajuste visual de Venta rápida tras revisión del usuario:** las fotos de
  todas las tarjetas se veían recortadas. La cuadrícula ahora usa las mismas
  dimensiones que Cuenta personal (máximo 190, separaciones 10 y proporción
  0.9), conserva los botones `+`/`-` y muestra la foto completa en cuadrícula y
  lista. El ajuste de `ProductSaleCard` es opcional y los demás módulos
  conservan su comportamiento anterior. Pasaron las diez pruebas de
  `staff_quick_sale_page_test.dart`; el APK debug se recompiló con ambos flags.
  SHA-256: `F65CC47BE29AB989360D87A2F7170C86D59CB575169FF6CCF304AD4343055836`.
- Tras autorización, el APK actualizado se instaló con `adb install -r` solo
  en **M2004J19C** y su SHA-256 coincide con el generado. No se instaló en A60L
  ni se realizaron ventas. Falta que el usuario reabra y confirme visualmente
  tamaño, imagen completa y controles en la sesión Encargado.
- **Siguiente paso:** revisión visual en M2004J19C como Encargado; no presionar
  `+`/`-`, agregar consumos, reenviar propuestas ni cobrar. No hace falta
  repetir las pruebas SQL.

## Estado más reciente: refresco tras conflicto de Cuenta personal

- **Validación retomada en teléfonos:** el usuario conectó y desbloqueó ambos;
  no se reinstaló la aplicación. ADB confirmó el paquete instalado, y se abrió
  la app en M2004J19C. El usuario confirmó visualmente la pantalla principal sin
  error en los dos y el rol Mesero en ambos.
- **Lectura de Cuenta personal:** ambos teléfonos abrieron la misma cuenta de
  prueba. El usuario confirmó 4 unidades en consumo y 16 disponibles en ambos
  (20 en total); reportó un importe de cuenta de 160 pesos. Esto coincide con
  las 4 unidades vigentes confirmadas en el servidor y no con la copia vieja
  que mostraba 2 consumidas y 18 disponibles.
- **Bandeja de revisión remota:** en ambos dispositivos el icono de Revisión
  manual mostró la misma propuesta, base 2 y propuesta 3. La propuesta no se
  aplicó, reenvió ni descartó. No se agregaron consumos ni se realizó un cobro.
- **Borrador local de A60L — inspección de solo lectura:** con el teléfono
  conectado y sin reinstalar ni alterar la app, se leyó una copia temporal de
  la única base SQLite del ámbito activo. La tabla
  `staff_personal_account_change_outbox` existe, pero no tiene filas en ningún
  estado. Por tanto, actualmente no queda un borrador local persistido que se
  pueda recuperar desde A60L. No se puede atribuir con certeza cuándo se perdió.
  La propuesta remota base 2/propuesta 3 sigue intacta y visible en ambos
  dispositivos; no inferir que el outbox local existe a partir de ella.
- **Resultado de validación:** el refresco de la cuenta y la consulta de la
  revisión remota funcionan en ambos teléfonos; la cuenta muestra 4 unidades en
  consumo y 16 disponibles. El outbox local de A60L está vacío. No recrear el
  borrador, no crear otro conflicto y no cobrar mientras la propuesta remota
  permanezca solo para revisión.
- **Pausa web:** el usuario no pudo acceder desde web. No se usó el navegador
  como sustituto ni se validó ese canal; la prueba se completó en los teléfonos.
- **Decisión del usuario (21/12/26):** no realizar una nueva prueba; mantener
  intacta la revisión remota actual. No hay un borrador local de A60L que
  recuperar; no crear otro conflicto para sustituirlo ni aplicar o descartar
  automáticamente la propuesta. La cuenta vigente sigue con 4 unidades en
  consumo y 16 disponibles.
- **Prevención para futuras actualizaciones:** no usar un flujo de instalación
  que desinstale la app. Antes de actualizar, respaldar los datos necesarios y
  comprobar que la firma del APK sea compatible; usar `adb install -r` y
  detenerse si falla, sin desinstalar como alternativa.
- **Servidor y piloto actuales:** con autorización del usuario se concedió
  `EXECUTE` a `authenticated` para `staff_personal_account_checkpoint`,
  `staff_personal_save_versioned`, `staff_personal_checkout_versioned` y
  `staff_personal_review_pending`; se verificó que `anon` siguiera sin acceso.
  Los APK de ensayo llevan ambos flags activados, pero el modo versionado sigue
  apagado por defecto en el código. El proyecto compartido está etiquetado
  como producción y también se utiliza para estas pruebas; no usar datos de
  operación normal. Esta fase todavía no está lista para producción.
- La prueba en dos teléfonos confirmó el conflicto remoto: base obsoleta de 2,
  propuesta de 3 y cuenta vigente de 4 unidades; el servidor dejó la propuesta
  en `review_required`, sin aplicarla ni cobrarla.
- En `special_client_page.dart`, al recibir ese estado se conserva primero el
  borrador local y luego se recargan la cuenta vigente, las reservas y la
  bandeja remota. No se aplica ni descarta la propuesta. Así se evita seguir
  mostrando disponibilidad calculada desde la copia antigua.
- Pasaron 15 pruebas Flutter dirigidas, el análisis Dart de la pantalla,
  `dart format --output=none --set-exit-if-changed` y `git diff --check`.
  El APK debug dual ARM se compiló con `STAFF_PILOT_ENABLED=true` y
  `STAFF_PERSONAL_ACCOUNT_VERSIONED=true`.
- La primera actualización con `flutter install` informó que desinstaló la
  versión anterior; eso pudo borrar datos locales. Después, `adb install -r`
  instaló el mismo APK en ambos teléfonos sin solicitar otra desinstalación y
  el comando de inicio terminó correctamente. En la continuación del
  20/12/26, ADB confirmó `MainActivity` en ambos y el usuario confirmó que
  visualmente ambos estaban en la pantalla principal sin errores.
- La propuesta remota `review_required` permanece confirmada en el servidor;
  no se ha hecho otro consumo ni cobro. No dar por preservado el outbox local
  hasta comprobarlo en pantalla. Para próximas actualizaciones, no permitir una
  desinstalación automática; `adb install -r` debe fallar sin borrar datos si
  existe incompatibilidad de firma.
- Como ambos teléfonos se quedaron sin batería, se levantó la app web con
  `STAFF_PILOT_ENABLED=true` y `STAFF_PERSONAL_ACCOUNT_VERSIONED=true`. El
  navegador integrado muestra la pantalla de login en `http://127.0.0.1:8765`;
  no se inició sesión ni se escribió información. El almacenamiento del
  navegador es independiente y no verifica el outbox local de A60L. El usuario
  informó después que no tiene acceso desde web; no se investigó esa causa y
  se decidió esperar a los teléfonos.
- **Windows:** el EXE actualizado sigue pendiente; la compilación anterior se
  bloqueó por componentes faltantes de MSBuild. Verificar la instalación de
  Visual Studio con desarrollo de escritorio C++, MSVC y Windows SDK antes de
  reintentarlo. No confundir este pendiente con la validación Android.
- **Validación antes del commit de la pausa:** pasaron 25 pruebas Flutter
  dirigidas de migraciones, recuperación del cobro, cola versionada, acceso de
  personal y visualización de stock; `git diff --check` pasó. Se detuvo el
  servidor web local al acordar esperar a los teléfonos. No se diagnosticó ni
  corrigió el acceso web, ni se dio por terminada la validación en dispositivos.

## Estado previo (histórico): cierre del 20/12/26

Los pendientes y estados de instalación que siguen corresponden a este corte;
el bloque más reciente de arriba los reemplaza cuando haya diferencias.

- **Continuación posterior — bandeja y control de revisiones:** la pantalla
  opt-in consulta la bandeja remota paginada en bloques de 50, comprueba los
  cursores y conserva el acceso a la bandeja local. Muestra lado a lado la
  base y la propuesta, deduplica las propuestas que aparecen en ambas fuentes
  y no las aplica ni descarta automáticamente.
- **Escrituras coordinadas:** la instalación de prueba añade un trigger a
  `personal_customer_accounts`; inserciones, actualizaciones y eliminaciones
  incrementan la revisión usada por checkpoints, también desde las RPC
  heredadas y las escrituras directas. Se quitaron los incrementos manuales de
  las RPC versionadas para no duplicar revisiones dentro de una transacción.
  La identidad compuesta de la cuenta queda inmutable. Si una escritura
  heredada coincide con una operación versionada en curso, el trigger rechaza
  la escritura con `PST02` para evitar invertir el orden de bloqueo.
- **Verificación de esta continuación:** pasaron las pruebas dirigidas de la
  cola y flujo de pantalla, análisis Dart y PGlite. En la base de prueba real
  se confirmó que una escritura concurrente falla con `PST02`; las filas
  sintéticas se eliminaron y se verificó que no quedaran. También se verificó
  que los RPC versionados siguen sin permiso para `authenticated` y `anon`.
- **Pendiente de decisión y validación:** no se añadió una acción para aplicar
  o descartar propuestas. El usuario eligió conservarlas solo para revisión
  manual; no se aplican ni se descartan. Falta comparar permisos y funciones
  efectivas del servidor, probar concurrencia/recuperación en PostgreSQL
  aislado y validar en dos dispositivos.
- **Instalación en la base indicada como prueba:** el usuario confirmó que el
  proyecto enlazado es su base de prueba y autorizó continuar. Se instalaron
  en una sola transacción las dependencias de reservas globales, el guardado y
  cobro personal con stock y el protocolo versionado. Supabase etiqueta el
  proyecto enlazado como `production` y no tiene ramas de vista previa; esa
  etiqueta no demuestra por sí sola que existan datos reales. No se cambió
  ninguna cuenta existente.
- **Continuación posterior:** se preparó la migración SQLite v66 a v67 y una
  cola local para cambios versionados de Cuenta personal. Conserva la solicitud
  antes de enviarla, la recupera con el mismo UUID y separa los conflictos y
  rechazos de stock para revisión manual. Valida identidad, contenido y
  revisión de la respuesta; no sustituye una instantánea más reciente.
  Las recuperaciones simultáneas de la misma solicitud se concilian sin borrar
  otros cambios. Se conectó al flujo original de pantalla y al cobro como
  experimento opt-in, apagado por defecto.
- **Protección de recuperación del cobro:** SQLite v68 conserva en el outbox
  una instantánea local de la cuenta al iniciar el cobro. La conciliación solo
  vacía la cuenta y libera sus reservas si nombre, consumos, fecha de edición
  y estado sincronizado siguen coincidiendo; una cuenta reabierta después de
  perderse la respuesta se conserva. Cobros pendientes creados antes de v68 se
  concilian sin limpiar la cuenta ni sus reservas.
- **Verificación posterior:** el análisis dirigido de Dart pasó. Pasaron 57
  pruebas Flutter dirigidas de cobro, cola versionada, migraciones y bandejas
  de SQLite afectadas; también pasó `node --test
  test\staff_sale_recording_test.cjs` con PGlite. Las RPC simuladas no prueban
  una integración con el servidor desplegado ni con teléfonos.
- **Integración experimental en pantalla:** la pantalla original puede usar
  checkpoints, guardados y cobros versionados si se compila con
  `STAFF_PERSONAL_ACCOUNT_VERSIONED=true`; el valor predeterminado es `false`.
  La recuperación reutiliza el mismo UUID, muestra cambios locales para
  revisión manual y no reintenta automáticamente rechazos de stock. Los
  borradores se conservan al actualizar la pantalla; mientras haya uno sin
  confirmar se bloquean nuevas ediciones, cobro y transferencia.
- **Límites pendientes:** la bandeja remota es de solo lectura y las
  propuestas no se pueden resolver ni descartar. La coordinación por trigger
  y su conflicto concurrente ya se validaron en la base indicada como prueba.
  Los RPC versionados permanecen sin conceder y el flag de la app sigue
  apagado. Falta validar el flujo con sesión real y en los dos dispositivos.
- **Verificación de integración:** pasaron 22 pruebas Flutter dirigidas de
  Cuenta personal, cola versionada y stock; también pasó
  `test\staff_access_flow_test.dart`, el análisis Dart y la prueba PGlite de
  `test\staff_sale_recording_test.cjs`. No sustituyen pruebas con SQL instalado
  en un entorno de ensayo ni validación en teléfonos.
- **Estado:** trabajo experimental en la base indicada como prueba, **no listo
  para producción**. No se instalaron APKs con esta solución ni se habilitaron
  los RPC versionados. No se modificaron promociones existentes ni se probó la
  reserva global entre teléfonos.
- **Ya preparado:** instantánea coherente de stock y reservas por contexto,
  identidad persistente de Venta rápida en SQLite y cobros experimentales
  protegidos de Mesa, Comanda y Cuenta personal. Se instaló en la base indicada
  como prueba un protocolo versionado de Cuenta personal con cola durable de
  revisión manual. Las RPC versionadas no se concedieron a `authenticated`;
  la integración de aplicación queda apagada por defecto. La primera
  integración de Venta rápida se retiró por no resolver la identidad durable,
  las respuestas inciertas y el cobro/liberación atómicos; no volver a activarla
  sin resolverlos. Las rutas anteriores y escrituras heredadas aún no están
  coordinadas.
- **Siguiente paso prioritario:** probar el flujo en la app de ensayo con las
  concesiones mínimas necesarias, primero solo lectura de la bandeja. Después
  validar guardado y recuperación en los dos dispositivos; mantener la
  política de propuestas solo para revisión y el flag apagado hasta completar
  esas pruebas.
- **Después:** completar Venta rápida durable, coordinación de escrituras
  administrativas, consumos tardíos, cancelaciones y cobros; integrar la
  disponibilidad contextual sin descontar dos veces la reserva propia.
  Comparar definiciones, permisos, RLS y rutas efectivas del servidor antes
  de cualquier despliegue. Mantener el rechazo `PST04` de consumos para
  revisión manual y sin reintentos automáticos; solo Venta rápida caduca
  tras 15 minutos. La autorización del usuario permite modificar datos de
  prueba, pero no equivale a haber desplegado ni validado la solución.
- **Validación realizada:** pasaron cinco pruebas PGlite dirigidas de reservas,
  servicios y cobros, y dos pruebas Flutter de migración v65 a v66 y caché.
  PostgreSQL 17.12 aislado verificó instantáneas y carreras entre reservas y
  cobros protegidos en ambos órdenes; también comprobó guardados y cobros de
  Cuenta personal con versiones en ambos órdenes. No cubre todas las escrituras ni sustituye
  las pruebas en dispositivos. Para repetir concurrencia, con Docker activo,
  establecer `STAFF_POSTGRES_DB_CONTAINER` y ejecutar las pruebas
  `staff_global_stock_postgres_concurrency_test.cjs` y
  `staff_table_postgres_concurrency_test.cjs`; crean bases aisladas propias.
- **No rehacer ni borrar:** conservar `.vscode\settings.json` y los archivos
  no rastreados de `supabase\.temp`, ajenos a este avance. Las secciones
  inferiores conservan el historial; prevalece este cierre ante discrepancias.

## Cierre anterior: 17/12/26, 23:55 CST

**Frase para continuar:** «Continuar reservas globales desde el cierre del
17/12 en AVANCE_AISLAMIENTO; seguir las fases sin rehacer promociones ni
dar por probados los teléfonos».

- **Estado real:** reservas globales pendientes e incompletas. Hay código y
  pruebas locales, pero no se desplegó el SQL de reservas ni se instaló una
  APK con esta solución. La revisión manual de `PST04` funciona en las
  pruebas locales, no está validada en teléfonos. Los commits locales más
  recientes de esta fase son `89a01cf`, `ab87293` y `b594fb2`.
- **Fase 1 — disponibilidad:** integrar catálogo y existencias compartidas de
  Venta rápida, Mesas, Comandas y Cuenta personal, incluyendo productos base,
  promociones y presentaciones. No descontar dos veces la reserva propia ni
  exponer detalles de cuentas de otros usuarios.
- **Fase 2 — escrituras:** integrar todas las operaciones de personal y
  administración con el mismo mecanismo de reserva y bloqueo; atender
  aperturas en conflicto y consumos tardíos sin perder historial.
- **Fase 3 — cierre y conciliación:** conectar cobros, liberaciones y
  cancelaciones sin descontar dos veces; completar revisión offline. El
  consumo rechazado por falta de existencias queda para revisión manual, sin
  reintentos automáticos; solo se retira tras comprobación en el servidor.
  Solo los carritos abandonados de Venta rápida vencen a los 15 minutos.
- **Fase 4 — validación previa:** comparar las funciones efectivas del
  servidor antes de reemplazarlas y probar la concurrencia con PostgreSQL
  real aislado. Las pruebas PGlite no prueban concurrencia real. No desplegar
  parcialmente ni presentar resultados locales como si fueran remotos.
- **Fase 5 — instalación y pruebas reales:** después de integrar y verificar
  la solución, coordinar despliegue y APK para ambos teléfonos. Comprobar
  reservas y liberaciones entre los cuatro módulos, dos dispositivos y sus
  roles; producto base, presentación y promoción; offline, rechazo y revisión
  manual; y cobro sin doble descuento. Probar también creación, edición y
  cobro de promociones, que aún no se han validado completamente.
- **Qué se validó realmente en teléfonos:** se recuperó COCA-ADOBADA en
  Redmi y se volvió a abrir Mesa 1 conservando la promoción; en A60L se vio
  la promoción en el catálogo de Mesa. No se verificó la reserva global entre
  teléfonos ni se probaron todas las operaciones de promociones. La APK
  actual no resuelve las reservas globales.
- **Esta noche:** no se necesita ninguna prueba ni cobrar o cerrar cuentas
  para continuar mañana. Los datos son ficticios y el usuario autorizó
  modificarlos; conservarlos cuando no haga falta cambiarlos y no rehacer las
  promociones ya recuperadas. Para la fase 5 harán falta los dos dispositivos.
- En el árbol de trabajo quedan cambios ajenos en `.vscode\settings.json` y
  archivos no rastreados en `supabase\.temp`; preservarlos, no incluirlos en
  commits ni borrarlos. Las secciones inferiores son historial; ante
  contradicciones, prevalecen este cierre y las decisiones más recientes.

## Preflight posterior al 17/12/26

- El 19/12/26 se volvió a ejecutar el conjunto dirigido de reservas globales:
  `node --test test/staff_global_stock_test.cjs
  test/staff_table_service_test.cjs test/staff_personal_account_test.cjs`
  pasó los 3 casos PGlite. La suite Flutter de acceso de personal, cuentas
  personales, Mesa y descarga de promociones pasó las 4 pruebas ejecutadas.
  Estos resultados siguen siendo locales y no prueban concurrencia real ni
  teléfonos.
- Docker Desktop no está disponible en esta sesión. El intento de
  `supabase status` mostró que no podía conectar con el daemon; el volcado
  remoto de esquema quedó bloqueado por la misma condición. No se creó ningún
  archivo de esquema remoto ni se modificó el proyecto enlazado.
- No se ejecutó SQL en producción, no se instaló APK nueva, no se cobró ni se
  cerró una cuenta y no se rehizo ninguna promoción. Continuar por la fase 4:
  comparar las definiciones efectivas del servidor y permisos cuando Docker o
  una conexión PostgreSQL controlada estén disponibles; después integrar y
  validar la solución completa antes de despliegue.

## Corrección de la integración de Venta rápida: 19/12/26

- PostgreSQL 17.12 aislado validó bloqueo real por negocio: con 10 unidades,
  el primer actor reservó 6 y el segundo recibió `PST04` al competir por las
  mismas existencias.
- La conexión experimental a esa RPC se retiró al revisarla: no se confirmó
  su despliegue, el UUID se perdía al reiniciar,
  la respuesta incierta y el borrador offline no se conciliaban, y la liberación
  después del cobro no era atómica. Las pruebas anteriores no cubrían esos
  casos. La pantalla vuelve a su comportamiento anterior; Venta rápida no está
  conectada a reservas globales.
- El volcado remoto falló por autenticación; más tarde se realizó la
  comparación parcial de funciones indicada abajo. No se reemplazó SQL remoto, no se
  instalaron APK y no se tocaron promociones. La prueba local de concurrencia
  no valida las otras rutas de escritura ni los teléfonos.

## Continuación local: identidad y concurrencia entre módulos

- Se preparó en el SQL experimental `staff_stock_reserved_other_quantities`:
  devuelve cantidades agregadas por producto base excluyendo solo el carrito,
  cuenta, servicio o mesa administrativa autorizados para el contexto. Una
  consulta global no incluye identificadores ni detalles de cuentas ajenas.
  Promociones y presentaciones se expanden a sus componentes. La función
  comprueba permisos, usa el bloqueo por negocio y falla ante incoherencias;
  cuando no hay todavía un contexto propio, el cliente deberá pedir `all`.
  Esta consulta solo devuelve reservas y no debe combinarse con otra lectura
  independiente de stock físico.
- Las pruebas PGlite comprueban contextos propios, permisos `view_all`,
  acceso denegado, carrito vencido, consumos tardíos y mesa reemplazada por un
  servicio activo. PostgreSQL 17 verificó la vista propia y la agregada de
  otro usuario; también verificó que una consulta espere una reserva en curso
  antes de mostrar el agregado confirmado. No se conectaron pantallas ni se
  desplegó la función; las escrituras heredadas aún no participan necesariamente
  del bloqueo.
- Se preparó además `staff_stock_context_snapshot`, que obtiene stock físico
  y reservas ajenas al contexto autorizado en una sola instantánea. Reutiliza
  una función privada de permisos y agregación; solo devuelve productos base
  y cantidades, sin datos de cuentas ajenas. La variante global usa el mismo
  mecanismo con contexto `all`. La reserva propia se excluye según el estado
  confirmado en el servidor; aún falta conciliar los cambios locales offline
  y evitar que el cliente la descuente dos veces.
- Pasaron los tres casos PGlite dirigidos y la prueba en PostgreSQL 17.12
  aislado. Esta última pausó la lectura mientras otra transacción modificaba
  stock y reservas: la vista global conservó `10:4` y la posterior `4:6`;
  la vista contextual conservó `10:2` y la posterior `4:3`. También rechazó
  una consulta cuyos permisos se revocaron mientras esperaba el bloqueo.
  Esto verifica coherencia de lectura, no que las escrituras heredadas o los
  cobros respeten el bloqueo. No se desplegó ni conectó a pantallas.
- Se preparó en SQLite v66 una identidad persistente de reserva de Venta
  rápida, aislada por usuario y negocio en cada instalación. La migración
  desde v65 conserva el carrito. Reabrir la base o solicitar la identidad en
  paralelo conserva el mismo UUID. Todavía no se conecta a ninguna RPC:
  faltan persistir y conciliar operaciones inciertas y coordinar el cobro.
- Una prueba repetible en PostgreSQL 17.12 aislado verifica el bloqueo real
  entre una reserva de promoción de Venta rápida y, por separado, Cuenta
  personal, Mesa y Comanda. Se comprobó que la segunda sesión espera el
  bloqueo y recibe `PST04`, que no se guardan esos consumos y que el stock
  físico no cambia. No cubre escrituras administrativas, cobros ni teléfonos.
- Se logró consultar el servidor enlazado en modo estrictamente de solo
  lectura, sin credenciales adicionales. Las RPC de reservas globales no
  aparecen; sí aparecen las funciones de catálogo, Cuenta personal y Mesa.
  Se compararon los cuerpos de guardar cuenta y agregar consumo con los
  borradores locales. Sus diferencias incluyen el bloqueo y las validaciones
  nuevas; se debe preservar la definición efectiva al preparar el despliegue.
- Las tablas remotas de productos, mesas y cuentas tienen RLS habilitado y
  conceden escrituras al rol autenticado. Hay políticas permisivas y también
  restrictivas, además de disparadores en productos y mesas: no se debe
  concluir el alcance del acceso solo por las concesiones. Los cuerpos de
  cuatro guardas consultadas no llaman directamente al bloqueo compartido
  ni a la comprobación de reservas; falta evaluar llamadas indirectas y
  coordinar las rutas administrativas heredadas. La tabla de consumos de
  personal no concede escrituras directas a ese rol. No se modificaron
  funciones ni datos remotos. La revisión de permisos y cobros no está completa.

## Continuación local: cobro protegido de Mesa y Comanda

- Se preparó `staff_table_checkout_reserved` como envoltura experimental del
  cobro existente, sin conceder ejecución a `authenticated`. Toma el bloqueo
  por negocio, bloquea los productos afectados, comprueba que las existencias
  cubran las reservas totales y delega el cobro y cierre atómicos originales.
  Así no vuelve a reservar el consumo propio y preserva las reservas ajenas.
  Respeta la configuración de existencias negativas y conserva el rechazo de
  pagos insuficientes. Un reintento confirmado reutiliza el recibo original.
- PGlite comprobó instalación repetida, permisos, pago insuficiente, rechazo
  ante reservas superiores al stock, recuperación con el mismo identificador,
  reintento idempotente y cobro de presentación y promoción en Mesa y Comanda.
  Las pruebas no modificaron las promociones del servidor.
- PostgreSQL 17.12 aislado probó ambas secuencias: cobro seguido de una reserva
  competidora y reserva confirmada antes del cobro. Con diez unidades, el
  cobro de cuatro dejó seis disponibles para la reserva ajena; una solicitud
  de siete esperó y recibió `PST04`, mientras una de seis se conservó.
- **Todavía no está conectado ni habilitado para la aplicación.** La ruta
  anterior sigue sin coordinarse; quedan Venta rápida y el resto de rutas de Cuenta personal,
  ajustes tardíos, cancelaciones y escrituras administrativas heredadas. El
  bloqueo solo protege las operaciones que lo usan y no sustituye la revisión
  del SQL efectivo y permisos del servidor. No se desplegó ni se probaron
  teléfonos. La solución completa sigue sin estar lista para producción.

## Continuación local: cobro protegido de Cuenta personal

- Se preparó `staff_personal_checkout_reserved`, sin conceder ejecución a
  `authenticated`. Comprueba permisos y propiedad o `view_all`, compara los
  consumos con la cuenta confirmada y comparte el bloqueo global antes de
  delegar al registro atómico de la venta. La comprobación de reservas ahora
  se comparte de forma privada con el cobro protegido de Mesas y Comandas.
- PGlite verificó permisos, cuenta ajena, pago insuficiente, datos desactualizados,
  reserva competidora, cierre, reintento con el mismo identificador y
  recuperación del comprobante. También se comprobó la opción existente de
  permitir existencias negativas. PostgreSQL 17.12 aislado verificó carreras
  con Venta rápida en ambos órdenes y confirmó el cierre, el stock y la
  reserva restante; se repitieron también las pruebas reales globales.
- **Bloqueo pendiente:** guardar Cuenta personal envía una lista completa sin
  versión esperada. Si otra pantalla cobra mientras una copia antigua sigue
  abierta, un guardado posterior podría volver a registrar consumos ya cobrados.
  El bloqueo serializa las operaciones, pero no identifica esa copia antigua.
  Hace falta un protocolo de versión/generación y conciliación que también
  permita abrir legítimamente una cuenta nueva después del cobro. El usuario
  eligió conservar esos cambios para **revisión manual**, sin modificar
  automáticamente la venta cobrada. La preparación experimental posterior
  se describe en la siguiente sección.
- La RPC de venta original continúa accesible según sus concesiones existentes
  y no usa esta envoltura. No conectar ni habilitar el cambio hasta coordinar
  todas las rutas y comparar los permisos efectivos del servidor. No se
  desplegó SQL, no se cambió ninguna promoción y no se probaron teléfonos.

## Continuación local: versiones y revisión de Cuenta personal

- `staff_personal_account_versioned_partial.sql` prepara instantáneas
  asociadas al actor, negocio, cliente y revisión, y solicita un UUID estable
  por guardado. Un guardado de una revisión anterior conserva en el servidor
  tanto la lista original como la propuesta y devuelve `review_required`;
  no modifica la cuenta ni la venta. Repetir el mismo UUID y contenido devuelve
  el resultado original; reutilizarlo con otro contenido se rechaza.
- El cobro protegido versionado comprueba la revisión, cierra la cuenta y
  avanza la versión en la misma transacción. Tras el cobro deja libre la
  cuenta vacía para que otro mesero pueda abrir una nueva; repetir el cobro
  no vuelve a vaciar una cuenta reabierta. La consulta de revisiones es
  paginada y limita los datos al autor o al personal con `view_all`.
- Las pruebas PGlite comprueban permisos, aislamiento, revisión durable,
  reapertura, idempotencia, paginación y choque con un identificador de venta
  anterior. PostgreSQL 17.12 aislado comprobó dos carreras: un guardado antiguo
  esperando al cobro queda para revisión; un cobro esperando a un guardado
  más reciente falla con `PST02` sin cerrar ni descontar.
- **Limitaciones decisivas:** las versiones solo avanzan por las nuevas RPC;
  las rutas anteriores, transferencias y escrituras administrativas pueden
  eludirlas. Antes de habilitar hay que coordinarlas y cerrar los accesos
  alternativos tras comparar el servidor real. La cola durable local
  experimental ya está preparada, pero no conectada a la pantalla ni al cobro;
  tampoco existe una acción para resolver las revisiones. Si el dispositivo
  está desconectado, estas pruebas no garantizan la conservación local. No
  desplegar ni presentar la revisión manual como terminada.

## Revisión manual de consumos rechazados: continuación

- El usuario eligió **revisión manual** cuando el servidor rechaza un consumo
  por falta de existencias: no reintentar automáticamente y permitir retirarlo
  únicamente después de verificar el servidor.
- Implementación local: SQLite versión 65 conserva `stock_rejected` en cada
  consumo rechazado con `PST04`, incluso al reabrir el adaptador. La
  sincronización omite esos consumos y la pantalla original muestra el
  aviso. Desde el botón de quitar se solicita confirmación y se verifica en
  línea: si el servidor ya confirmó, no se elimina; si no hay conexión o la
  respuesta es inválida, se conserva. Al confirmar la retirada se guarda en
  el servidor experimental una marca durable con identificación, producto,
  cantidad, precio y fecha; un reintento posterior de ese UUID no lo inserta.
  La marca y el registro de consumos usan bloqueos coordinados por negocio y
  solicitud. Ningún consumo confirmado se elimina mediante esta operación.
- Se probó la pantalla de Mesa con transporte simulado, rechazo persistente
  y sin reintento al actualizar, una nueva instancia del adaptador,
  desconexión, respuesta inválida, consumo ya confirmado y retirada.
  PGlite probó idempotencia, permisos, auditoría y rechazo de reenvío. Estas
  pruebas no demuestran concurrencia real ni funcionamiento en teléfonos.
- Correcciones durante esta fase: inicialmente faltaba inicializar la nueva
  columna al construir un consumo en memoria; las pruebas fallaron y se
  corrigió. Dos pruebas de migración usaban bases parciales sin tabla de
  consumos; la migración ahora crea las tablas si faltan antes de agregar la
  columna. Al probar la pantalla, el total desbordaba 0.5 píxeles y se hizo
  flexible solo su etiqueta. Se repitieron 37 pruebas Flutter y pasaron.
- **Todavía no desplegar ni instalar para probar reservas globales.** La RPC
  de retirada y su tabla son experimentales; deben desplegarse junto con el
  reemplazo de consumo y el bloqueo global, después de resolver escrituras
  administrativas, catálogos, cobros/cancelaciones, servicios en conflicto y
  consumos tardíos, y comprobar concurrencia en PostgreSQL real. El comportamiento
  anterior descrito más abajo, que reintentaba `PST04`, fue sustituido por la
  decisión de revisión manual. No se cambiaron promociones, cuentas del servidor
  ni las APK instaladas.
- Siguiente integración: el catálogo de personal todavía devuelve stock físico;
  Venta rápida descuenta localmente su carrito y la pantalla de Mesa descuenta su
  orden. No basta con restar todas las reservas en el servidor: también se
  descontaría dos veces la propia. La instantánea contextual anterior está
  preparada localmente; falta conciliarla con los borradores y conectar los
  cálculos de cada catálogo solo cuando las escrituras estén coordinadas.

## Historial: consumos de personal y avisos, antes de la revisión manual

- **Continuar aquí:** completar conciliación de consumos pendientes y conectar
  todas las escrituras y lecturas antes de desplegar; no volver a modificar
  promociones que ya se recuperaron ni cerrar cuentas de prueba.
- Se preparó `supabase\staff_global_stock_table_partial.sql`, sustitución
  experimental de la RPC de consumo de Mesas y Comandas de personal. Para un
  servicio activo, comparte el bloqueo por negocio y comprueba la reserva
  antes de insertar; un reintento idéntico no vuelve a reservar y un UUID
  reutilizado con otros datos se rechaza. Los servicios en conflicto conservan
  los consumos para auditoría y los consumos tardíos en servicios cerrados
  conservan su tratamiento anterior: ninguno de los dos pasa por el nuevo
  control de stock activo. Sus consecuencias deben resolverse antes del
  despliegue; no representan una garantía de stock disponible.
- El adaptador de la pantalla original conserva los consumos rechazados o
  pendientes en la base local e informa que no están confirmados, incluyendo
  el código `PST04` cuando corresponde. Al reintentar exitosamente, consulta
  el estado guardado y deja de marcar como pendiente un consumo confirmado.
  Los demás errores de servidor al agregar siguen notificándose como errores;
  no se crean pantallas alternativas ni se borran borradores.
- **Limitación importante:** aún no hay una operación para quitar o resolver
  explícitamente un consumo de personal rechazado desde la pantalla. Al
  actualizar se vuelve a intentar enviar; podría confirmarse si después hay
  stock. No desplegar ni presentar este comportamiento como conciliación
  terminada. Los borradores offline no deben desaparecer silenciosamente.
- Pasaron `node --test test\staff_global_stock_test.cjs
  test\staff_table_service_test.cjs test\staff_personal_account_test.cjs`
  en PGlite, y `flutter test --dart-define=STAFF_PILOT_ENABLED=true
  test\staff_access_flow_test.dart test\staff_table_service_sync_test.dart`.
  También pasó `flutter analyze` sobre los dos archivos Dart modificados.
  En la primera ejecución Flutter, la prueba general falló en Informes porque
  su dato simulado estaba una hora después del inicio y podía quedar fuera del
  intervalo cerca de medianoche; se ajustó el dato al inicio del intervalo y
  se repitió correctamente. No fue un fallo de la reserva.
- Estas pruebas no cubren concurrencia real de PostgreSQL ni pruebas entre
  teléfonos. Falta integrar los movimientos administrativos, catálogos,
  cobros y cancelaciones con el mismo bloqueo, evitar doble descuento y
  verificar la definición remota antes de aplicar cualquier RPC. No se
  desplegó SQL, no se instaló APK nueva y no se cobraron cuentas en esta fase.

## Reservas globales: continuación del 17/12/26, 23:05 CST

- En el borrador local, `staff_stock_assert_change` calcula por producto base
  la diferencia entre la reserva anterior y la nueva, considerando
  promociones y presentaciones. Comprueba únicamente los incrementos contra
  el stock menos las reservas globales y usa el mismo bloqueo transaccional
  por billar que Venta rápida. Así no se cuenta dos veces el carrito propio,
  se puede reducir aunque ya haya sobre-reserva y un rechazo conserva la
  reserva anterior. Una reserva vacía se puede liberar sin depender de que
  sigan activos sus productos.
- Se preparó `supabase\staff_global_stock_personal_partial.sql` para que
  guardar una Cuenta personal de personal consulte esa diferencia antes de
  guardar, manteniendo el control de propiedad y sin descontar el inventario.
  Es una sustitución experimental de la RPC actual, no se ha aplicado al
  servidor; comparar su definición efectiva y políticas antes de desplegar,
  para no sobrescribir correcciones posteriores. Solo coordina con otras
  operaciones que utilicen el mismo bloqueo;
  las escrituras administrativas heredadas y las demás rutas aún no lo usan.
- Pasaron `node --test test\staff_global_stock_test.cjs
  test\staff_personal_account_test.cjs` en PGlite. Cubren reserva de Cuenta
  personal contra carrito, reintento sin doble reserva, aumento rechazado sin
  borrar la cuenta, reducción, cambio de promoción a producto base, permisos,
  liberación y preservación del stock físico. No son pruebas de concurrencia
  real en PostgreSQL. Docker seguía sin daemon disponible.
- **Todavía no está listo para probar como solución global en los teléfonos.**
  Falta integrar escritura y lectura en Mesas, Comandas, Venta rápida y
  administración; actualizar el catálogo sin revelar cuentas ajenas ni contar
  dos veces la propia; cobros y cancelaciones; reconciliar consumos offline y
  mostrar conflictos; probar concurrencia real y desplegar de forma coordinada.
  No se cambió la APK instalada ni el servidor. Continuar aquí sin cerrar
  cuentas de prueba ni modificar las promociones recuperadas.

## Inicio de integración de reservas: 17/12/26, después de 22:51 CST

- El usuario preguntó si debía cobrar las cuentas para continuar: **no hace
  falta cobrarlas ni cerrarlas** para implementar las reservas. Pidió también
  no deshacer funciones de promociones que ya trabajaban.
- En el borrador local de reservas globales se corrigió un caso que omitía
  consumos: un servicio de personal en conflicto podía ocultar la reserva de
  la mesa ya ocupada. Ahora solo un servicio activo sustituye las órdenes
  heredadas de esa mesa; los consumos del servicio en conflicto se mantienen
  sumados. La prueba `node --test test\staff_global_stock_test.cjs` verifica
  mesa ocupada con conflicto, además de servicio activo y conflicto juntos.
- Este ajuste se probó en PGlite local y **no se desplegó**. No constituye la
  integración completa: faltan conectar todos los módulos y sus escrituras,
  concurrencia entre ellos, cobro sin doble descuento, conciliación offline y
  pruebas reales en ambos teléfonos. No presentar el borrador como terminado.
- El cálculo de reservas introducido anteriormente provocó que Mesa se
  bloqueara al encontrar la promoción sin componentes. Aún no se ha
  determinado qué hizo que faltaran esos componentes; no afirmar que se
  conoce la causa. La recuperación de COCA-ADOBADA en el Redmi y la
  visualización del catálogo en A60L sí se probaron como se describe abajo;
  creación, edición y cobro de promociones no se han validado completamente.

## Prueba real posterior: 17/12/26, 22:49 CST

- El usuario conectó el A60L y autorizó instalar y probar. Se instaló la misma
  APK con `adb -s SOSPIROA60L4223004563 install -r`; ADB informó `Success`,
  conservó la base existente y el SHA-256 instalado coincide con el del Redmi.
  Ambas aplicaciones se abrieron con sus sesiones existentes: administrador
  en Redmi y mesero 2 en A60L.
- En Redmi, Mesa 1 mostró realmente el error de COCA-ADOBADA sin componentes.
  La nueva revisión consultó el servidor y mostró **1 COCA COLA y 1 SABRITAS
  ADOBADAS**. El primer intento de restaurar falló por `TimeoutException` de
  8 segundos en la segunda consulta; no se escribió nada. La consulta
  siguiente también agotó el tiempo. Tras recuperar conexión se reintentó y
  la restauración sí terminó: Mesa 1 abrió con COCA-ADOBADA, cantidad 1 e
  importe de consumo $55. Se salió y volvió a entrar, y la promoción seguía
  visible con la misma cantidad. No se cobró ni se modificó la orden.
- En A60L, el mesero abrió una Mesa 3 ya ocupada y el catálogo mostró COCA
  COLA, SABRITAS ADOBADAS y COCA-ADOBADA sin error de formato. No se agregó ni
  quitó ningún consumo: los consumos confirmados del personal no tienen una
  operación simple de eliminación en esa pantalla. El A60L mostró 24
  disponibles para la promoción en Mesa 3; el Redmi mostró 23 en Mesa 1,
  donde ya hay una promoción en la orden. Son contextos diferentes y esta
  observación no prueba un recálculo global correcto: las reservas globales
  siguen sin implementar ni probar entre módulos. No presentar esta APK como
  solución a ese pendiente.
- Las pruebas llamadas «simuladas» son pruebas automáticas con servidor de
  prueba; no son un modo ni una restricción de la APK instalada. La aplicación
  instalada usa la conexión configurada real. La verificación anterior sí se
  efectuó con los teléfonos y el servidor enlazado, cuyos datos son ficticios
  según el usuario. Sigue pendiente probar otras operaciones y módulos, además
  de implementar las reservas globales.

## Estado anterior: 17/12/26, 22:36 CST

**Continuar aquí:** probar la recuperación de COCA-ADOBADA en el Redmi con la
APK instalada; después implementar reservas globales entre módulos. No volver a
empezar por roles ni rehacer los cambios de promociones ya documentados. Las
secciones anteriores a esta son historia y sus prohibiciones de instalar o
modificar datos ficticios han sido sustituidas por la autorización siguiente.

- El usuario aclaró que todos los datos del teléfono y la base son ficticios,
  que la aplicación aún no está en uso real y que se pueden modificar. Pidió
  hacer funcionar promociones, instalar para probar y realizar las reservas
  globales. También había aceptado coordinar una pausa breve de edición de
  promociones. Esta autorización no justifica afirmar que algo fue probado
  cuando todavía no se ha probado ni perder cambios pendientes silenciosamente.
- Se instaló en el Redmi M2004J19C (`0118caba0507`) con
  `adb -s 0118caba0507 install -r build\app\outputs\flutter-apk\app-debug.apk`.
  ADB informó `Success` y `lastUpdateTime=2026-12-17 22:36:27`; las bases
  locales siguen presentes. La APK de depuración se compiló con
  `--dart-define=STAFF_PILOT_ENABLED=true`, **sin** habilitar
  `OWNER_ATOMIC_PROMO_SYNC`. Su SHA-256 es
  `FEFA23C8DE81AFF53688A0D5EEBA27963150126997875B3AE197D5D9B1342051`.
  La aplicación no se abrió después de instalar porque el teléfono estaba
  usando otra aplicación. La sesión guardada estaba vencida y la aplicación
  deberá renovarla al abrir; no se renovó por fuera ni se alteraron credenciales.
  El A60L también apareció conectado (`SOSPIROA60L4223004563`), pero no se
  instaló ni se realizaron pruebas en él.
- Si Mesa muestra error por promoción sin componentes, en su pantalla de
  error existe **REVISAR PROMOCIONES SIN COMPONENTES**. Seleccionar
  COCA-ADOBADA, pausar la edición de promociones en todos los dispositivos,
  comprobar que la vista previa muestra una COCA COLA y unas SABRITAS
  ADOBADAS y confirmar **RESTAURAR EN ESTE TELÉFONO**. La recuperación solo
  rellena la promoción local que no tiene ningún componente; no modifica la
  orden ni escribe en la nube. Después vuelve a cargar la mesa. Si la lista
  no coincide, cancelar: una lectura no vacía no demuestra por sí sola que
  una edición heredada terminó. El servidor aún permite escrituras antiguas
  por pasos, así que debe mantenerse la pausa durante toda la confirmación.
- El servidor sigue teniendo COCA-ADOBADA activa, revisión 0 y dos componentes
  en una consulta de solo lectura. La vista previa nueva usa una única consulta
  relacionada a productos y componentes y se vuelve a consultar antes de
  restaurar. Se validan sesión y billar, revisión, promoción sincronizada,
  ausencia de conflicto, eliminación o edición pendiente, componentes locales
  vacíos y productos integrantes válidos. La inserción local es transaccional;
  no reemplaza composiciones existentes. Un cambio de sesión, lista remota o
  datos locales aborta la recuperación. No se desplegó SQL ni se activaron las
  políticas atómicas experimentales. Falta probar la consulta relacionada con
  la sesión real renovada y confirmar el resultado en el teléfono; el éxito de
  instalación no significa que la promoción ya fue restaurada.
- Pasaron las pruebas dirigidas de descarga y cola de promociones, recuperación
  desde Mesa con datos simulados y `staff_access_flow_test.dart`; también el
  análisis Dart dirigido y `git diff --check`. Se probaron red fallida,
  componentes inválidos, pendientes locales, cambio remoto, cambio de sesión,
  componentes locales aparecidos durante la confirmación y restauración en
  SQLite aislado. La prueba de interfaz conserva la orden y bloquea el cobro
  ante el error. La primera ejecución de esta prueba falló por intentar pulsar
  antes de que terminara la consulta asíncrona; se corrigió la espera.
- El primer intento de compilación falló con `PathExistsException` porque los
  recursos generados bajo `build\app\intermediates\flutter\debug\flutter_assets`
  tenían atributo de solo lectura. Se quitó ese atributo únicamente en los
  recursos generados y la segunda compilación terminó correctamente. No se
  borraron datos de la app ni se modificaron los recursos originales.
- **Reservas globales siguen pendientes y no se desplegaron.** El borrador
  `supabase\staff_global_stock_partial.sql` calcula reservas entre fuentes y
  prototipa Venta rápida, pero no integra de forma atómica las rutas de mesas,
  comandas, cuentas personales y cobros, ni reconcilia borradores offline.
  La existencia completa entre teléfonos no es todavía correcta. Implementar
  y probar agregar, editar, quitar, cancelar, cobrar, concurrencia, conflictos
  y prevención de doble descuento; solo Venta rápida abandonada vence a los
  15 minutos. El cálculo local existente no constituye reservas globales.

## Continuación posterior del 17/12/26: carga de Mesa

- En el código local, el detalle de Mesa valida las existencias antes de
  mostrar el catálogo, también si la promoción sin componentes está en la
  propia orden. Si falla la carga, muestra el error y permite reintentar sin
  modificar la cuenta. Mientras carga o existe ese error, el botón de cobro
  está deshabilitado. La inicialización simultánea se evita.
- La prueba simulada reproduce la promoción sin componentes dentro de la
  mesa, comprueba que la orden permanece igual y que no puede cobrarse, agrega
  componentes solo en la base aislada de prueba y verifica que el reintento
  vuelva a habilitar el cobro. El canal Realtime se simuló sin WebSocket real,
  por lo que la prueba termina sin los temporizadores del intento anterior.
  Durante la validación se detectó que el botón de cobro estaba fuera del
  cuerpo de la pantalla y seguía habilitado al fallar la carga; se corrigió.
- Pasaron `flutter test --no-pub test\personal_account_stock_display_test.dart
  test\owner_promo_download_test.dart test\owner_promo_sync_test.dart` y el
  análisis Dart dirigido. También pasó `test\staff_access_flow_test.dart`;
  su fallo anterior dependiente de la hora no se modificó. Esto **no recupera
  los componentes del Redmi**, no valida la operación en teléfonos ni
  resuelve las reservas globales. No se instaló APK, no se cambió la base del
  teléfono ni se desplegó SQL.

## Retomar aquí: 17/12/26, 21:45 CST

**Palabras para continuar:** «Continuar COCA-ADOBADA desde el avance del
17/12, después reservas globales». Leer esta sección y las siguientes antes de
editar. No comenzar por roles, por el archivo de personal etiquetado ni por
otra interfaz; conservar las pantallas administrativas originales y todo lo
que ya funciona. No rehacer los diagnósticos ni los cambios sin necesidad:
verificar únicamente lo que pueda haber cambiado desde el 17/12.

**Orden concreto:**

1. Continuar la recuperación segura de COCA-ADOBADA. La información del Redmi
   y del servidor registrada abajo es de ese día y puede cambiar. Preparar una
   solución que no sobrescriba ediciones pendientes ni acepte composiciones
   parciales, y que preserve los datos locales y la cuenta de prueba.
2. En la solución atómica experimental, resolver la coordinación de versiones,
   permisos y escrituras antiguas, migración de pendientes, conflictos
   visibles, imágenes, conexión sin acceso real al servidor y pruebas de
   concurrencia en PostgreSQL aislado. No habilitar el indicador, desplegar
   sus políticas, instalar APK ni escribir directamente en la base del
   teléfono como atajo sin una intervención preparada, probada y autorizada.
3. La protección local de errores iniciales de Mesa ya está implementada y
   probada mediante simulación; falta probarla en el dispositivo y revisar
   errores posteriores durante la actualización en tiempo real. No rehacer el
   intento anterior retirado: ver la continuación más reciente arriba.
4. Después completar reservas globales, no solo el cálculo local de tarjetas.
   Reservar al agregar; solo los carritos abandonados de Venta rápida vencen
   tras 15 minutos. Mesas, comandas y cuentas personales no caducan por
   tiempo. Conservar borradores offline y conflictos para reconciliación.
5. El usuario dijo que el A60L está disponible, pero **no pudo conectarlo en
   esta sesión**. Cuando sea posible, solicitar conexión y autorización de
   depuración para inspeccionar primero sin escribir y luego acordar las
   pruebas entre dos meseros. Su ausencia no impide continuar el trabajo
   local. El usuario acepta coordinar una pausa breve de edición de
   promociones cuando llegue el momento; no se inició todavía.

## Continuación del 17/12/26: recuperación segura

- El Redmi M2004J19C se detectó conectado. Una lectura de su base en memoria, sin
  modificarla, volvió a encontrar COCA-ADOBADA activa y marcada como
  sincronizada, con revisión local 0 y cero componentes. Es una copia de
  lectura, no una instantánea transaccional. En una consulta posterior de
  solo lectura al servidor, la misma promoción seguía activa con revisión 0
  y dos componentes: una COCA COLA y unas SABRITAS ADOBADAS. Las consultas
  no bloquean ediciones posteriores ni autorizan una recuperación automática.
- En esa copia local se encontró una coincidencia por nombre para cada uno
  de esos dos productos, activos y marcados como sincronizados; no había una
  operación atómica pendiente para la promoción. Una comparación en memoria
  confirmó que los IDs locales de esos dos componentes coinciden con los
  consultados en el servidor, con cantidad uno cada uno. Esto no descarta
  escrituras antiguas pendientes en otros dispositivos ni cambios posteriores.
- En el modo experimental de descarga atómica, si una promoción ya tiene
  componentes locales y llega una composición distinta con la misma
  revisión, ahora se informa el conflicto y se revierte la descarga completa
  sin reemplazar los datos. Una promoción sin componentes puede recuperarse
  cuando se cumplan los requisitos del modo; esto no demuestra que los
  componentes remotos sean completos mientras haya clientes antiguos.
- Pasaron `flutter test --no-pub test\owner_promo_download_test.dart
  test\owner_promo_sync_test.dart test\personal_account_stock_display_test.dart`
  y el análisis Dart dirigido. La prueba adicional comprueba que el conflicto
  preserve la promoción y revierta también los cambios a otro producto en la
  misma transacción. También pasó antes la prueba simulada de Cuenta personal
  con el indicador experimental activado; no es una APK distribuible.
- Se intentó manejar con reintento un error de carga del detalle de Mesa,
  mostrando el error y un botón para reintentar sin tocar la cuenta. La prueba
  simulada primero encontró un desbordamiento de 0,5 píxeles en la interfaz;
  al ajustar el entorno de prueba, el reintento funcionó en la simulación,
  pero el canal Realtime/WebSocket dejó temporizadores activos y la prueba no
  terminó limpiamente. Se retiraron tanto el cambio de interfaz como esa prueba,
  sin alterar el comportamiento anterior: el manejo de errores de carga de
  Mesa sigue pendiente y no se debe dar por resuelto. Las tres pruebas
  dirigidas anteriores se repitieron después de retirar el intento y pasaron.
- **Sin reparación física todavía.** No se cambió la base del Redmi ni el
  servidor, no se instaló APK, no se habilitó el indicador y no se tocó la
  mesa. Docker sigue sin estar disponible. Mantener las advertencias y
  prioridades siguientes, incluidas la coordinación de versiones, los
  conflictos visibles y las reservas globales pendientes.
- El usuario confirmó el 17/12 que la Mesa 1 Pool observada es una cuenta de
  prueba y que el segundo teléfono está disponible. Esto no autoriza por sí
  solo a cobrar, cerrar o borrar la cuenta; acordar cualquier prueba antes de
  modificarla. El usuario acepta coordinar una pausa breve de creación,
  edición y eliminación de promociones en todos los dispositivos cuando
  llegue el momento; no se ha iniciado esa pausa.

## Inicio exacto para la próxima sesión (15/12/26, 23:20 CST)

**Frase para retomar:** «Continuar recuperación segura de COCA-ADOBADA en
Redmi y después reservas globales; leer inicio de AVANCE_AISLAMIENTO».
Empezar aquí, no por roles ni por una nueva interfaz. Revisar también el
estado de Git y los cambios guardados antes de editar; no rehacer lo que ya
está implementado ni tratar lo simulado como validación en teléfonos.

**Prioridad 1: regresión de promociones.**

1. La promoción real COCA-ADOBADA está activa en el Redmi pero, según la
   lectura local de solo consulta, no tiene componentes en esa base. En la
   lectura remota conservaba una COCA COLA y unas SABRITAS ADOBADAS. No
   inventar componentes ni concluir que una lista no vacía está completa.
2. El cálculo introducido en `dfabffd` puede bloquear Mesa y Cuenta personal
   al encontrar esa promoción sin componentes. La descarga normal no trae
   `promo_items`; es una causa plausible, no está demostrado cómo se perdieron.
   La protección de cobro nueva evita guardar una venta sin componentes, pero
   no recupera los datos ni repara el Redmi por sí sola.
3. La recuperación atómica está preparada en `ProductRepository` y probada
   únicamente con respuestas simuladas. El indicador
   `OWNER_ATOMIC_PROMO_SYNC` está desactivado por defecto: **no activarlo ni
   distribuirlo y no aplicar `supabase/owner_promo_atomic_partial.sql`**.
   Las versiones instaladas escriben producto y componentes por separado; las
   políticas del borrador pueden bloquearlas. Antes se requiere coordinar
   versiones y permisos, migrar pendientes heredados sin sobrescribirlos,
   resolver conflictos visiblemente, revisar rutas de administrador y
   personal, errores de carga, imágenes y red conectada sin servidor; probar
   concurrencia en PostgreSQL aislado real.
4. No cobrar, cerrar ni editar la Mesa 1 Pool observada sin acordarlo: tenía
   cronómetro e importe elevados. El 17/12 el usuario confirmó que es una
   cuenta de prueba, pero aún debe acordarse cualquier operación sobre ella.
   No borrar datos ni reinstalar desde cero.

**Prioridad 2: reservas globales**, después de encaminar la recuperación sin
regresiones. La existencia completa en Mesas/Comandas mientras se consume en
Cuenta personal **no es el resultado final correcto**. El borrador
`supabase/staff_global_stock_partial.sql` no está integrado ni desplegado.
Faltan crear, editar, quitar, cancelar y cobrar desde todos los módulos,
reserva atómica ante concurrencia, actualización, reconciliación offline,
conflictos visibles y prevención de doble descuento. Reservar al agregar;
solo los carritos abandonados de Venta rápida vencen tras 15 minutos. Mesas,
comandas y cuentas personales no vencen por tiempo. Los borradores offline
son provisionales y deben validarse al reconectar conservando conflictos.
No usar producción para ensayos destructivos ni desplegar el borrador.

**Qué quedó y no se debe confundir con lo pendiente:**

- Hay correcciones locales para mostrar existencias de promociones y cajas
  en las pantallas originales, y una protección transaccional de cobro.
  No cambiar la interfaz de administración por pantallas alternativas ni
  modificar permisos ajenos a esta tarea.
- Pasaron pruebas simuladas de recuperación, cola, cálculo y visualización
  de Cuenta personal, además del análisis Dart dirigido. En la prueba de
  pantalla: 18 Coca, 20 Adobadas y 4 Coca reservadas dan 14 promociones y
  2 cajas de seis; al liberar, 18 y 3. PGlite no sustituye concurrencia real.
  La primera ejecución nueva de pantalla falló por plugins sin simular; se
  corrigieron los mocks y después pasó con y sin indicador experimental.
- La prueba de integración de personal pasó antes, pero una ejecución
  posterior falló en Kardex a las 23:17: el dato simulado suma una hora al
  inicio del rango y cae fuera del día. Es un problema de esa prueba pendiente
  de corregir y repetir, no prueba de que la promoción o los teléfonos
  funcionen. No empezar mañana por ese fallo secundario.
- Comandos dirigidos ya usados: `flutter test --no-pub
  test/owner_promo_download_test.dart test/owner_promo_sync_test.dart`,
  `flutter test --no-pub --dart-define=OWNER_ATOMIC_PROMO_SYNC=true
  test/owner_promo_sync_test.dart` y `flutter test --no-pub
  test/personal_account_stock_display_test.dart`, este último también con
  el indicador experimental para la prueba simulada. Son pruebas locales,
  no autorización para distribuir esa compilación.
- El Redmi conserva la APK piloto anterior; los cambios de esta sesión no se
  instalaron, ni se cambió su base, ni se desplegó SQL. El A60L no estaba
  conectado. No se confirmó físicamente la prueba de dos meseros: agregar un
  producto a Cuenta personal, actualizar el otro teléfono, quitarlo y volver
  a comprobar cliente y cantidad. Tampoco repetir el cobro de la mesa.
- Preservar `.vscode/settings.json` y `supabase/.temp/` como cambios ajenos
  al trabajo; no incluirlos en el commit ni descartarlos. El archivo de
  personal etiquetado en la solicitud no requiere cambios para esta tarea.

## Preparación de recuperación de promociones (15/12/26)

- Se preparó un indicador de compilación `OWNER_ATOMIC_PROMO_SYNC`, desactivado
  por defecto. Cuando se habilita expresamente, todos los repositorios usan la
  misma modalidad, incluido el repositorio que procesa la cola de reintentos.
- En esa modalidad experimental, con conexión disponible la carga espera la
  instantánea remota validada antes de devolver el catálogo. Sin conexión de
  red detectada, conserva la copia local. Una falla de servidor con red
  detectada se informa y no se reemplaza por una lista supuestamente válida;
  falta contemplar el caso de red conectada sin acceso real al servidor.
- Las pruebas simuladas comprueban recuperación de componentes ausentes,
  conservación de ediciones pendientes y rechazo de respuestas inválidas.
  Con el indicador activado, una prueba de Cuenta personal arranca con la
  promoción sin componentes locales, los recupera desde HTTP simulado y
  muestra su disponibilidad. La cola también se probó con el indicador
  activado. El SQL atómico pasó su prueba aislada PGlite; eso no equivale a
  PostgreSQL real ni a un despliegue.
- **No activar el indicador ni desplegar el SQL todavía.** Las versiones
  anteriores escriben promociones en pasos separados y el SQL restrictivo
  impediría esas escrituras. Faltan coordinar versiones y permisos, resolver
  conflictos visibles, validar imágenes y concurrencia real, revisar permisos
  y errores de carga en todas las pantallas, incluido personal, y preparar una
  migración segura de cambios locales pendientes. No se modificaron datos del
  Redmi ni de Supabase, y la mesa permanece sin tocar desde herramientas.

## Avance local posterior al reporte (15/12/26)

- Cuenta personal administrativa muestra ahora el stock calculado con las
  reservas locales de los componentes, en lugar de restar únicamente la
  reserva del ID de la promoción. Las tarjetas de presentaciones en Cuenta
  personal, Mesas/Comandas y Venta rápida muestran unidades vendibles sin
  volver a dividir por las piezas de la caja.
- Se agregó una protección local al registrar una venta: si una promoción no
  tiene componentes en SQLite, se rechaza el cobro antes de guardar la venta o
  sus movimientos. Esto no recupera los componentes y tampoco garantiza que
  una lista no vacía sea completa.
- Prueba de interfaz con datos simulados: 18 Coca, 20 Adobadas y 4 Coca
  reservadas en una mesa muestran 14 promociones y 2 cajas de 6; al liberar
  esas reservas y actualizar muestran 18 promociones y 3 cajas. También
  pasó la prueba transaccional del rechazo de cobro, las pruebas del cálculo y
  el flujo de personal simulado. El análisis Dart dirigido no encontró errores.
  La prueba de informes ya existente registra avisos por Supabase sin
  inicializar, aunque termina correctamente.
- Una ejecución posterior de `test/staff_access_flow_test.dart` falló en
  Kardex a las 23:17: el dato simulado suma una hora al inicio del rango y
  queda fuera del día solicitado. No se modificaron Informes ni esa prueba;
  falta hacerla independiente de la hora y repetirla.
- **Todavía no está solucionado el problema del Redmi**: la descarga normal
  no recupera los componentes. No se debe cargar automáticamente una lista
  parcial mientras las versiones anteriores editan promociones en varias
  operaciones separadas. Tampoco se ha completado ni desplegado la reserva
  global; la prueba PGlite del borrador pasó, pero Docker no estaba disponible
  y no se probaron transacciones concurrentes en PostgreSQL real.
- Los cambios anteriores están solo en el código local, sin APK instalada ni
  SQL desplegado. No modifican la promoción ni la mesa del usuario. Mantener
  la mesa abierta y no repetir el cobro hasta resolver los componentes.

## Reporte de pruebas: promociones y Cuenta personal (15/12/26)

- El usuario confirma que ya aparecen los productos en Mesas y Comandas. No
  confirmó todavía la prueba de reserva y liberación entre los dos meseros.
  Ver la existencia completa en Mesas/Comandas mientras hay un consumo en
  Cuenta personal es una limitación conocida: la reserva global entre módulos
  sigue pendiente, no es el comportamiento final solicitado.
- Las capturas muestran en Mesa 1 Pool un consumo de la promoción
  COCA-ADOBADA y una pantalla roja con `Bad state: La promoción COCA-ADOBADA
  no tiene componentes`. Cuenta personal muestra el mismo error al cargar.
  La mesa también muestra un cronómetro y un importe elevados: no cobrar,
  cerrar ni modificar esa cuenta sin revisar antes si es de prueba o real.
- El usuario confirmó que las capturas son del Redmi con administrador y que
  intentó cobrar, pero apareció el error al entrar a Mesas o Comandas y no
  avanzó. No repetir el cobro sin revisar previamente el estado de la cuenta.
- Diagnóstico posterior de solo lectura: en una de las bases locales del
  Redmi la promoción existe, está activa y sincronizada, pero tiene cero
  componentes locales. En el servidor, esa misma promoción conserva dos:
  una COCA COLA y unas SABRITAS ADOBADAS. Se consultó solo esa promoción,
  sin escribir; no se ha restaurado ni modificado ningún dato. La lectura
  local fue una copia en memoria de la base, no una prueba transaccional.
- El cálculo de componentes introducido en `dfabffd` lanza ese error cuando
  no recibe componentes. En el flujo de administrador, Mesa calcula reservas
  de la orden y Cuenta personal calcula las reservas antes de terminar de
  cargar; esto explica cómo una promoción sin componentes disponibles en el
  catálogo local puede bloquear ambas pantallas. La lectura normal descarga
  productos, pero no sus componentes: es una causa plausible de la ausencia
  local, aunque no se ha reconstruido cómo ocurrió en este dispositivo.
- La descarga normal de `ProductRepository` no descarga componentes de
  promociones; existe una descarga atómica preparada, pero está desactivada
  y no se debe activar ni desplegar sin completar sus requisitos. Verificar
  el origen y estado de los componentes antes de decidir una corrección:
  no inventarlos, borrar promociones, consumos o datos, ni ignorar el error
  usando existencias supuestas.
- Pasaron las pruebas locales `stock_requirement_calculator_test.dart` y
  `owner_promo_download_test.dart` (3 pruebas). La segunda usa el modo
  atómico preparado con HTTP simulado: no demuestra que la descarga normal ni
  el dispositivo estén correctos. Solo estaba conectado el Redmi 9 al revisar.
  No se cambió código, SQL, datos ni APK al recibir este reporte.
- Continuar por esta regresión y preservar la cuenta abierta. Diseñar la
  recuperación de componentes desde servidor sin sobrescribir cambios locales
  pendientes ni aceptar composiciones parciales de ediciones concurrentes.
  No basta con esconder el error o habilitar el sincronizador atómico
  incompleto. Probar carga, consumo y cobro sin duplicar operaciones antes de
  volver a la integración global de existencias.

La continuidad anterior se actualizó el 14 de diciembre de 2026, 23:32 CST.

## Continuidad prioritaria: existencias compartidas (14/12/26)

**Estado real:** las dos correcciones de catálogo y reservas por producto
idéntico en Cuenta personal están desplegadas en Supabase. Por solicitud del
usuario se compiló e instaló la APK piloto actual en el Redmi 9 M2004J19C;
`adb install -r` respondió `Success` y el SHA-256 instalado coincide con el
APK compilado: `CCFDF04615EC7E560CF323F030D234AA1985566AD0F7A0A5460991C004BC1A1B`.
El A60L no estaba conectado y conserva la APK anterior de las 21:40. No se
desinstaló ni se borraron datos. La instalación no equivale a una prueba
funcional. El servidor global preparado sigue solo en el repositorio: no dar
por resuelto el stock entre todos los puntos de venta ni la caducidad de
carritos; no desplegar `staff_global_stock_partial.sql` en este estado.

**Decisiones confirmadas:** reservar al agregar al carrito. Solo el carrito
abandonado de Venta rápida vence después de 15 minutos sin actividad. Mesas,
comandas y cuentas personales nunca vencen por tiempo: liberar al quitar el
consumo, cobrar/cerrar o cancelar. En línea se requiere reserva global; sin
conexión permitir borradores provisionales identificados y validar al
reconectar, conservando los conflictos. No se puede garantizar visibilidad
instantánea de un teléfono desconectado.

**Lo probado localmente:** cálculo 18 Coca-Cola + 20 Adobadas = 18 promociones;
descuento cruzado de promociones/presentaciones; pruebas PGlite de cuenta
personal, catálogo y prototipo de reservas, incluyendo vencimiento de Venta
rápida. El 14/12 por la noche pasaron 3 pruebas Node/PGlite, 2 pruebas Flutter,
análisis Dart dirigido y `git diff --check`. PGlite no sustituye pruebas de
transacciones concurrentes PostgreSQL reales ni pruebas en teléfonos.

**Siguiente fase sin repetir:** completar una fuente de reservas global
persistente para administradores y personal, integrando todas las rutas de
guardar, editar, quitar, cancelar y cobrar en venta rápida, mesas, comandas y
cuentas; evitar doble descuento y validar atómicamente concurrencia en servidor.
Conectar catálogo y actualización en tiempo real para todos los puntos,
renovación/liberación y vencimiento solo de Venta rápida; integrar borradores
offline y conflictos, respetar permisos, privacidad y reglas de cobro.
La preparación SQL todavía no protege las demás escrituras ni está conectada
a la app. Revisar coherencia de promociones y presentaciones entre Dart y SQL.
Probar con PostgreSQL real concurrente, y después pedir autorización para
desplegar y actualizar la APK piloto con el script verificado.

**Pruebas posibles mañana con las APK instaladas y las correcciones del servidor:**

1. Con internet, iniciar sesión en ambos teléfonos con los dos meseros. Abrir
   y actualizar Mesas de billar y Comandas en cada uno. Confirmar si aparece el
   catálogo y si desapareció el mensaje `FORMATO`; anotar pantalla y código si
   vuelve a aparecer.
2. En Cuenta personal, elegir un cliente autorizado para prueba y guardar una
   unidad de un producto. Actualizar la pantalla del segundo mesero: el cliente
   con cuenta abierta no debería aparecerle y el stock de ese mismo producto
   debería reflejar una unidad reservada menos. Solo seleccionar el cliente,
   sin guardar consumo, aún no lo bloquea.
3. Quitar el artículo de prueba desde el primer mesero y actualizar el segundo:
   el cliente debe volver a estar disponible y recuperarse esa unidad. No
   cobrar ni registrar una venta real para realizar esta comprobación.
4. Anotar dispositivo, usuario/rol, pantalla, pasos, stock antes/después,
   resultado y cualquier código o captura. No probar todavía el vencimiento de
   15 minutos ni esperar stock compartido entre todos los módulos: esas partes
   no están terminadas ni instaladas.

La corrección del catálogo y la prueba de reserva anterior siguen pendientes de
confirmación física: desplegar SQL o instalar la APK no demostró por sí solo
que funcionen en las pantallas.

## Incidencias físicas reportadas: consumo, stock y catálogos (14/12/26)

- **Stock de Cuenta personal entre meseros:** el RPC ocultaba las cuentas de
  otros meseros por privacidad y entregaba stock bruto; el cálculo local solo
  descontaba las cuentas visibles. Por eso un mesero no restaba del catálogo lo
  reservado por otro. Cambio local: el RPC descuenta del stock mostrado las
  cantidades abiertas del mismo producto ID de otros actores, sin revelar
  cliente ni cuenta. La migración idempotente está en
  `supabase/staff_personal_stock_reservation_fix.sql`. PGlite confirmó stock
  10→9 para el otro mesero y regreso a 10 al eliminar el último artículo.
  Todavía no convierte reservas cruzadas entre una presentación, su producto
  padre y promociones.
- **Mismo cliente:** elegirlo sin agregar consumo no crea una reserva remota.
  La cuenta se asigna al primer artículo guardado; entonces deja de aparecer
  para el otro mesero y el servidor rechaza que el segundo guarde sobre esa
  cuenta. Quitar el último artículo elimina la cuenta y la libera. No se agregó
  un bloqueo temporal al solo seleccionar: requeriría liberación/expiración
  para no dejar clientes bloqueados si alguien abandona la pantalla.
- **Catálogo de Mesas/Comandas:** el preflight de solo lectura confirmó que la
  RPC desplegada ya devuelve los campos requeridos y que `anon` no tiene
  ejecución. La causa concreta de `FORMATO` son dos productos activos simples
  con `pieces_per_unit = 0`; el parser rechaza valores menores o iguales a cero.
  No se consultaron nombres ni IDs. Se preparó
  `supabase/staff_sale_catalog_contract_fix.sql` para devolver `1` en productos
  simples sin modificar sus filas, y excluir presentaciones hijas inválidas.
  La prueba PGlite cubre ese caso y permisos; aprobada.
- El usuario autorizó ambas migraciones. Se aplicaron a producción con
  `supabase db query --remote --yes --file` y las pruebas PGlite pasaron antes
  del despliegue. Verificación posterior: ambos marcadores de función activos;
  `authenticated` conserva EXECUTE y `anon` no tiene EXECUTE en ambas RPC.
  Siguen existiendo dos filas simples con `pieces_per_unit = 0`; no se tocaron
  esas filas. La RPC ahora entrega 1 para esos productos. No se modificaron
  existencias, cuentas ni permisos. No hace falta reinstalar: la APK piloto
  instalada el 14/12 ya incluye el cliente actual. Falta que el usuario
  actualice las pantallas y confirme las pruebas físicas.
- Pendiente funcional: recargar Cuenta personal en dos meseros y comprobar
  reserva/liberación; recargar Comandas y Mesas y verificar que aparece el
  catálogo con existencias. Mesas/Comandas no descuentan todavía las reservas
  de Cuenta personal en su propio catálogo.

## Corrección de instalación del piloto (14/12/26)

- Se corrigió el error del release instalado el 13/12 sin el piloto. Se compiló
  el código actual con `flutter build apk --debug --no-pub
  --dart-define=STAFF_PILOT_ENABLED=true` y se instaló con `adb install -r`
  en M2004J19C y A60L, sin desinstalar ni borrar datos. Android reportó ambas
  actualizaciones el 14/12 a las 21:40.
- En cada teléfono se verificó que el SHA-256 del APK instalado coincide con
  el compilado: `CF3A76BED520D2014BDD8F91C143F81EE0B7E20BDA83D2419E37CB7930A27291`.
  La app no se abrió desde herramientas; las pruebas funcionales siguen
  pendientes y no se modificaron cuentas, permisos ni SQL.
- Para evitar omitir el flag nuevamente, usar
  `.\scripts\install_staff_pilot.ps1 -DeviceId 0118caba0507,SOSPIROA60L4223004563`
  cuando se autorice actualizar ambos teléfonos. El script exige destinos,
  compila con el piloto, detiene el proceso ante errores y compara el hash en
  cada dispositivo. Se comprobó que un destino inexistente detiene el script
  antes de compilar. Un build genérico todavía puede omitir el flag: no usarlo
  para actualizar estos teléfonos de prueba.
- El primer intento se detuvo por archivos generados de solo lectura en
  `build/app/intermediates/flutter/debug/flutter_assets`. El script ahora quita
  ese atributo solo de los archivos generados en esa carpeta antes de compilar;
  no modifica los recursos originales. El segundo intento completó la
  compilación y ambas instalaciones.

## Instalación anterior sin piloto (13/12/26; reemplazada)

- Se generó `app-release.apk` con `flutter build apk --release`, versión
  `2.0.0+1`. Se instaló con `adb install -r` y se verificó en M2004J19C y
  A60L. La ruta del APK es `build/app/outputs/flutter-apk/app-release.apk`.
  La app no se abrió después de esta instalación.
- **Importante para la prueba:** esta compilación no incluyó
  `--dart-define=STAFF_PILOT_ENABLED=true`. El valor se obtiene con
  `bool.fromEnvironment` y por defecto es `false`; configuración y rutas del
  piloto de personal dependen de él. Esta compilación fue reemplazada por la
  APK con el piloto activado indicada en el corte más reciente.
- Pendiente: recibir los resultados funcionales del usuario. Anotar dispositivo,
  rol, pantalla, pasos, resultado esperado/obtenido y mensajes o diagnóstico si
  falla. La instalación está verificada, pero no equivale a validar los flujos.

## Nuevo reporte: cliente ocupado aparece libre para otro mesero

- El reporte está claro: el mesero que abrió la cuenta personal sí ve el
  consumo pendiente, pero otro mesero ve al mismo cliente como disponible.
- Causa encontrada: el RPC ya limitaba las cuentas abiertas por `actor_id`,
  pero devolvía todos los clientes. Como la pantalla arma las opciones de
  atención desde esa lista, ocultar solo la cuenta dejaba al cliente como si
  estuviera libre.
- Corrección local: el RPC ahora omite de la lista disponible los clientes con
  una cuenta abierta de otro mesero, sin ocultarlos al dueño ni a quien tenga
  permiso para ver todas las cuentas. También se agregó una migración
  incremental e idempotente para instalaciones existentes y una prueba de
  lectura/guardado entre dos meseros.
- La prueba SQL aislada en PGlite pasó, incluida la aplicación repetida de la
  migración, visibilidad del dueño, ocultamiento para el otro mesero y rechazo
  del intento de modificar esa cuenta. `git diff --check` también pasó.
- Con autorización del usuario, se aplicó la migración en el proyecto Supabase
  de producción. La verificación posterior confirma la nueva regla, EXECUTE
  para `authenticated` y ausencia de EXECUTE para `anon`.
- VS Code y Flutter muestran 5 destinos; Flutter identifica los teléfonos como
  M2004J19C y A60L. El usuario confirmó que M2004J19C es el Redmi 9 y autorizó
  limitar ahí la instalación. No se pudo abrir el selector: la interacción con
  VS Code fue interrumpida repetidamente por actividad del usuario. No se
  instaló una APK ni se hizo validación visual o consumo de prueba en ese corte
  de las 20:51; la instalación release posterior se registra arriba.
- Pendiente: verificar Cuenta personal en Redmi 9 con la APK del piloto
  instalada el 14/12. El filtro del servidor ya está activo y no requiere SQL
  adicional. La instalación no equivale a validar este reporte.

## Continuidad para mañana: revisión física del usuario

- Antes de la instalación release de las 23:14, a petición del usuario se abrió
  la APK debug en M2004J19C y A60L. Android confirmó proceso activo y actividad
  principal en primer plano; no se realizaron consumos de prueba desde
  herramientas. La APK release instalada después fue reemplazada por la APK
  del piloto del 14/12; falta que el usuario comparta los resultados de sus
  pruebas.
- Empezar por sus observaciones: Cuenta personal (clientes, promoción, agregar
  y quitar consumo, formulario y ausencia de pantalla roja) y catálogo de Mesas
  y Comandas. Si aparece el aviso de catálogo, anotar el código mostrado. Revisar
  primero las cuentas abiertas: un consumo anterior pudo guardarse pese al error.
- Las pruebas y el despliegue ya efectuados están en los cortes siguientes; no
  repetirlos por rutina. Luego abordar las reservas cruzadas reales entre
  cuentas, mesas y componentes de promociones, y continuar identificación del
  iniciador y privacidad de costos dentro de la integración de roles. Kardex
  y restablecimiento seguro de contraseñas siguen después de roles.
- La base anterior a este corte es `d9081c6`. Se prepara commit y push de las
  correcciones y este avance; consultar Git para confirmar su resultado. La
  corrección SQL de stock virtual ya está desplegada; no volver a desplegarla
  por rutina.

## Seguimiento: Cuenta personal del mesero

- Las capturas muestran promoción visible pero error al guardar consumo, el
  selector sin clientes y una pantalla roja. El log del teléfono confirmó que
  `_load` falló al buscar en SQLite un producto del catálogo remoto; por eso
  no publicaba en pantalla los clientes que sí llegaban del servidor. El guardado
  remoto ocurría antes del fallo de la reserva local: **un mensaje de error no
  demuestra que el consumo no se haya guardado**. Revisar la cuenta antes de
  repetir consumos; no se borraron cuentas ni clientes.
- Corrección local: el flujo staff calcula reservas con las cuentas visibles
  recibidas del servidor y no trata sus identificadores como productos SQLite.
  La carga publica el resultado completo, un error inicial ofrece reintento y un
  error de guardado vuelve a consultar antes de pedir revisar la cuenta. Las
  reservas entre distintas cuentas ocultas, mesas, promociones y componentes
  siguen sin estar garantizadas globalmente; no afirmar lo contrario.
- La prueba de UI reprodujo `_dependents.isEmpty`: antes aparece el error de
  `TextEditingController` eliminado durante la transición de cierre del
  formulario. Se espera a que termine el cierre antes de liberar controladores;
  se aplicó el mismo ciclo de vida al diálogo de cobro de esta pantalla.
- El mesero puede abrir el consumo y reducir cantidades sin permiso de cobro;
  el botón de cobro continúa oculto. Se usan unidades vendibles en el indicador
  de stock del catálogo staff.
- `flutter test --no-pub test\staff_access_flow_test.dart` pasó: cliente con
  cuenta remota y producto inexistente en SQLite, selección, promoción y
  producto normal, actualización, fallo simulado y recuperación, alta de
  cliente, cierre del diálogo y reducción de consumo. `flutter analyze --no-pub`
  sobre la pantalla y la prueba terminó sin diagnósticos.
- Con autorización, se compiló una APK debug aislada con
  `STAFF_PILOT_ENABLED=true` y se instaló con `adb install -r` en M2004J19C y
  A60L, conservando datos. Ambos dispositivos reportan el mismo SHA-256 que la
  APK compilada y actualización a las 21:46. Posteriormente se abrió la app a
  petición del usuario; no se crearon consumos desde estas herramientas. Falta
  la prueba física del flujo completo,
  sin repetir consumos guardados. El SQL de promociones se había desplegado
  previamente; Mesas/Comandas y reservas cruzadas permanecen pendientes.

## Corte anterior del 8 de diciembre: catálogo de consumo no se recupera al actualizar

Los estados de instalación, apertura y diagnóstico de este corte son históricos;
prevalecen las secciones de seguimiento y continuidad anteriores.

El usuario informa que, después de la actualización de ayer, Mesas de billar
y Comandas siguen mostrando que no se pudo cargar el catálogo; pulsar
«ACTUALIZAR» parece no cambiar el resultado. También señala que Cuenta personal
muestra un error con una captura adjunta.

- Git estaba en `d9081c6` (`master` al día con `origin/master`); solo
  `.vscode/settings.json` y `supabase/.temp/cli-latest` estaban modificados
  antes de este corte. Son cambios ajenos y se preservan.
- La instalación del 7 de diciembre quedó verificada por hash en ambos
  teléfonos; la versión instalada reporta `2.0.0`, actualizada el 7/12 a
  las 22:38. Hoy no se lanzó ni se reinstaló la aplicación para no interrumpir
  las pruebas del usuario. La captura se recibió en el chat, pero no quedó como
  archivo accesible en el workspace/Descargas inspeccionados.
- Se consultaron metadatos y definiciones de producción en modo solo lectura:
  `staff_personal_account_read` y `staff_personal_save_account` ya usan el
  booleano de activación y mantienen EXECUTE para `authenticated`, denegado a
  `anon`. El error `boolean = integer` del corte previo ya está corregido en
  esa base. Falta comparar con el error de la captura actual; no afirmar que
  Cuenta personal ya esté validada en pantalla.
- La RPC de catálogo `staff_sale_products(text)` existe, está concedida a
  `authenticated` (no a `anon`) y el cliente envía `p_billar_id`. Su guardia
  comprueba membresía activa, cambio obligatorio de contraseña y módulo padre.
  Los logs recientes disponibles en el dispositivo no contienen una falla
  reproducible; todavía se desconoce el código exacto que recibe ese mesero.
- Cambio local dirigido: ahora la pantalla mostrará el código PostgREST o
  `FORMATO` en vez del aviso genérico. «ACTUALIZAR» muestra
  «ACTUALIZANDO...» y bloquea toques repetidos durante la nueva consulta. La
  prueba integrada verifica tanto el código 42501 como que reintentar realiza
  otra consulta y recupera el catálogo. `flutter test --no-pub
  test\staff_access_flow_test.dart` pasó; `dart analyze` sobre los tres archivos
  modificados terminó con «No issues found».
- No se ha compilado ni instalado el cambio de diagnóstico; no se modificaron
  datos del negocio ni se desplegó SQL. Para el catálogo falta obtener el código
  que mostrará el cambio local; comprobar si Cuenta personal se probó tras el SQL
  del 7/12. La solicitud de autorización para instalar se canceló; no reintentar
  instalación sin una nueva autorización.
- El usuario compartió después una captura del assert de Flutter
  `InheritedElement.debugDeactivated` (`framework.dart:6281`,
  `_dependents.isEmpty`). La captura no incluye stack trace; el logcat disponible
  en ambos dispositivos no conservó la excepción, por lo que aún no se atribuye
  a un widget o flujo concreto. Investigar reproducción al abrir/guardar cliente
  y al seleccionar cliente, obteniendo pasos exactos o stack trace antes de
  cambiar ciclos de vida a ciegas.
- El usuario también reportó que Cuenta personal carga productos pero no
  promociones. Causa identificada: `staff_personal_account_read` enviaba el
  stock físico de cada fila; promociones y presentaciones guardan su
  disponibilidad de forma virtual, y `_visibleProducts` oculta productos con
  stock cero. El cambio calcula promociones desde componentes activos y
  presentaciones desde su producto base. Se añadió una migración incremental
  que reconoce la definición heredada, preserva permisos y falla explícitamente
  si no encuentra la expresión esperada. La prueba PGlite pasó aplicando dos
  veces la corrección del booleano y dos veces la migración de stock; confirmó
  promo con stock virtual 5, presentación con 5 unidades vendibles y promo con
  componente inactivo en 0.
- Con autorización del usuario, se enlazó el proyecto `app_integral_complete`
  (`lxsikbxeuktwufhmsucs`) y se aplicó únicamente
  `staff_personal_promo_stock_fix.sql` en producción. Verificación posterior de
  solo lectura: la función existe, contiene la expresión de stock virtual y ya
  no contiene la expresión antigua; `authenticated` conserva EXECUTE y `anon`
  sigue sin EXECUTE. No se instaló una nueva app ni se alteraron datos de negocio.
  Sigue pendiente comprobar las promociones en Cuenta personal desde un teléfono
  y revisar reservas cruzadas entre una promoción/presentación y sus productos
  base.
- Después del diagnóstico, continuar lo ya pendiente: identificar quién inició
  mesas/comandas/cuentas personales con datos confiables; seguir integración de
  privacidad de costos, sin repetir validaciones ya aprobadas.

## Reanudación para mañana: observaciones y roles

El usuario revisará los teléfonos y enviará sus observaciones. Este corte
prevalece sobre las indicaciones y estados históricos de entrega inferiores.

1. Revisar sus observaciones de las pruebas físicas sin repetir las pruebas
   automáticas aprobadas por rutina. Comprobar como mesero el catálogo y las
   existencias en billar y en la comanda que ya abrió; verificar también que
   Cuenta personal cargue después de la corrección del servidor. No generar
   consumos, compras o cobros ficticios en producción.
2. Implementar la identificación de **quién inició** mesas, comandas y cuentas
   personales para administrador, encargado y cajero autorizados. Distinguir
   iniciador de responsable actual cuando haya traspasos y no inventar autor
   en registros anteriores. Revisar sincronización, servicios offline y datos
   disponibles antes de cambiar servidor o cliente.
3. Continuar los pendientes de roles: completar la protección efectiva de
   costos y su migración compatible, después creación/edición y controles
   granulares de Inventario, Jugadores y Configuración; verificar Caja y turnos.
   Cajero, Encargado y Mesero son roles separados y configurables; conservar
   las pantallas administrativas. El detalle técnico está en la sección
   «Punto exacto de integración».
4. Revisar las reservas cruzadas de producto base, presentación y promoción,
   incluyendo consumos de otras mesas, sin suponer que la existencia mostrada
   es una reserva global. Después de roles continuar Kardex del administrador
   y restablecimiento seguro de contraseñas; Retas, Training y torneos siguen
   después.

**Estado de este corte:** APK debug actualizada en ambos teléfonos y verificada por hash;
pendiente validación visual y funcional del usuario. La corrección puntual SQL
de Cuenta personal se desplegó con autorización y sus permisos se verificaron;
no se desplegó la protección de costos. El usuario autorizó guardar este corte
en un commit de avance parcial y enviarlo a Git; consultar `git status` y
`git log` para el estado efectivo. `956b151` es el commit anterior y estaba
pendiente de push. Preservar los cambios ajenos `.vscode/settings.json` y
`supabase/.temp/cli-latest`. No publicar cambios adicionales sin autorización.

## Corte posterior: catálogo y comandas del mesero

Este corte complementa la reanudación siguiente. El usuario informó que el
mesero no veía existencias al agregar consumos en billar y comandas. Después
aclaró que la comanda estaba ocupada por él; ver detalles más abajo.

- Se identificó y corrigió localmente una causa del catálogo vacío: el
  personal sin Venta rápida buscaba productos en la base local administrativa
  en lugar del catálogo autorizado de ventas. Ahora se consulta el catálogo
  sin costos con el permiso de consumo correspondiente, sin otorgar Venta
  rápida; se valida el acceso nuevamente después de la consulta.
- La lista de mesas permanece visible si falla el catálogo y se muestra un
  aviso. Sin conexión se advierte si se usa catálogo guardado o si no existe.
  El personal ve existencias calculadas de presentaciones y promociones;
  Venta rápida filtra productos inactivos de la caché compartida.
- Pasaron 9 pruebas Flutter dirigidas del catálogo, el flujo del personal y
  visibilidad; incluyen un mesero sin Venta rápida, existencia de presentación,
  comanda libre cuando falla el catálogo y ausencia del botón de cobro. También
  pasó la prueba PGlite de servicios y visibilidad, con dependencia aislada.
  `dart analyze` de los siete archivos modificados y sus pruebas no reportó
  problemas. `flutter analyze` quedó detenido tras exceder tres minutos; no
  confundir ese intento con un análisis aprobado.
- Que una comanda libre aparezca en la prueba no confirma el comportamiento
  físico de la comanda ocupada. El servidor solo muestra al
  mesero mesas libres o propias, salvo permiso explícito para ver todas.
- La existencia mostrada no constituye reserva global: debe revisarse la
  interacción entre consumos de una misma base, presentaciones y promociones,
  así como consumos de otras mesas, sin inventar disponibilidad ni debilitar
  la validación al cobrar. Mantener el comportamiento seguro offline.
- En este primer corte no hubo despliegue SQL, instalación, commit ni push.
  La privacidad efectiva de costos sigue sin terminar ni activar; continuar la
  integración descrita abajo después de verificar el reporte de comandas. No repetir pruebas
  aprobadas salvo cambios relacionados o validación final.

### Aclaración del usuario y corrección de Cuenta personal

- El administrador ve la única comanda, que aparece ocupada porque la abrió
  un mesero; al mesero le faltaban los productos tanto en billar como en esa
  comanda. El administrador sí ve los productos del inventario. La corrección
  local del catálogo aún requiere validación física con la cuenta del mesero.
- La captura de Cuenta personal mostró `boolean = integer` en PostgreSQL.
  Los filtros de dos funciones trataban `products.is_active` como entero; la
  consulta de metadatos confirmó que en producción es booleano y ambas funciones
  tenían ese filtro incorrecto.
- Con autorización explícita se aplicó en producción únicamente
  `staff_personal_active_fix.sql`, que actualiza los filtros de las dos funciones
  sin reemplazar otros cambios de sus definiciones. Se verificó después que
  desapareció el filtro anterior, `authenticated` conserva EXECUTE y `anon`
  no lo tiene. En PGlite pasó la migración repetida, productos inactivos,
  permisos y flujo de Cuenta personal. También se corrigió el SQL base para
  evitar reinstalar el defecto. Falta prueba física; no se crearon consumos
  ni otros datos de prueba en producción.
- El usuario solicita que administrador, encargado y cajero puedan identificar
  quién inició cada mesa, comanda o cuenta personal. **Pendiente de implementar**:
  no confundir iniciador con responsable actual cuando haya traspasos. Revisar
  fuentes de datos de administrador y personal, visibilidad autorizada, inicio
  offline, sincronización y cuentas anteriores; no inventar autor si no hay
  evidencia. Mantener las pantallas administrativas originales.
- La APK con el catálogo corregido se compiló de forma aislada y se instaló
  con `adb install -r` en ambos teléfonos, conservando sus datos. Los hashes
  instalados coinciden con la APK compilada. El primer build falló al descargar
  SQLite y el segundo usó la caché local. Falta prueba visual y funcional;
  no se abrieron apps ni se crearon operaciones de prueba. La autorización del
  SQL fue exclusiva de Cuenta personal, no de la política de costos ni del
  instalador agrupado.

## Reanudación: integración de roles y pruebas en teléfonos

Este apartado complementa el corte más reciente y prevalece sobre los planes
y estados históricos de más abajo.
El usuario confirmó que **la aplicación funciona visualmente en ambos
teléfonos** y pidió documentar lo necesario para continuar mañana, sin repetir
lo ya realizado o validado.

### Punto exacto de integración

1. Retomar la separación de costos de Inventario, no rehacer las consultas
   protegidas ya preparadas. Integrar `inventory_view_cost` en el catálogo de
   permisos, formulario, alta/edición, plantillas, validaciones de Edge y
   restricciones/RPC SQL; comprobar dependencia de `inventory` y que las
   cuentas existentes no reciban permisos automáticamente. Mostrar el costo
   únicamente cuando se autorice. Registrar compras permite ver el costo
   anterior en Compras; gestionar proveedores por sí solo no.
2. Terminar la migración coordinada del cliente y servidor: ambas lecturas
   protegidas ya existen detrás de `STAFF_PROTECTED_PRODUCT_CATALOG`, apagado
   por defecto. Revisar todas las dependencias de `products`, los informes,
   ventas, proveedores y las demás políticas antes de cerrar lecturas
   directas. Verificar autorizados/no autorizados, cambios de sesión,
   revocación, cuentas antiguas, aislamiento por billar, paginación y
   operaciones con las políticas reales. No presentar el ocultamiento visual
   como seguridad mientras la tabla siga accesible.
3. Preparar una migración **incremental**, compatible con cuentas y clientes
   existentes, y un plan de transición/rollback; el instalador agrupado no es
   para negocios con personal existente. No aplicar solo
   `staff_product_cost_protection_partial.sql`: rompería clientes anteriores.
   Tampoco activar el flag del cliente sin el servidor compatible. No volver
   a aplicar el SQL parcial anterior después del cierre porque volvería a abrir
   la política de lectura.
4. Después completar creación/edición de productos para personal con permiso
   propio, controles de existencia/precio/costo independientes y auditoría;
   seguir con Jugadores y Configuración y verificar Caja y turnos. Mantener
   Cajero, Encargado y Mesero como roles separados y configurables, con las
   pantallas administrativas existentes.
5. Después de roles continuar Kardex del administrador y restablecimiento
   seguro de contraseñas; Retas, Training y torneos siguen después de roles.
   Atender también las anotaciones de las pruebas físicas del usuario.

**Ya realizado, no repetir por rutina:** SDK compartido reparado y análisis
dirigido aprobado; catálogos y borrador de política probados en PGlite;
repositorios y flujo de compras probados con 31 casos Flutter y un flujo
integrado; sin costo anterior se exige ingresar un costo válido, sin inventar
cero. La conciliación de stock con movimiento transaccional tiene su prueba
aislada; **no** completa el Kardex normal. Repetir pruebas solo al cambiar el
comportamiento relacionado o para la validación final de la integración.

**Estado de entrega histórico:** en ese momento el trabajo posterior a
`956b151`, incluido `staff_product_cost_protection_partial.sql`, seguía local
y sin commit ni push.
La APK anterior no incluía los últimos cambios de costos y Compras; la
instalación posterior y el SQL puntual desplegado se describen en el corte más
reciente. Preservar `.vscode/settings.json` y
`supabase/.temp/cli-latest`, que son cambios ajenos. No instalar, desplegar,
hacer commit ni push sin solicitud o autorización correspondiente.

### Pruebas físicas posibles (lista anterior al corte más reciente)

- En ambos equipos, con cada cuenta disponible, iniciar sesión y comprobar el
  nombre, puesto, módulos visibles y acceso permitido/denegado. El personal
  entra con usuario y contraseña; el jugador con correo y contraseña. Anotar
  si alguna cuenta no entra, sin compartir contraseñas ni datos sensibles.
- Como administrador y, si existe cuenta autorizada, como personal, abrir
  Inventario y Compras, buscar productos y revisar filtros, navegación y que
  no se corten controles. En Compras probar el carrito lleno y pestañas en
  ambas pantallas; se puede salir sin guardar para no alterar datos.
- En Informes > Caja revisar el ajuste horizontal; en Kardex revisar nombre,
  tipo y signo de movimientos ya existentes. La entrada inicial y los ajustes
  normales del administrador aún están pendientes y no deben darse por
  implementados.
- En Caja y turnos comprobar qué cuenta aparece al abrir el diálogo. Abrir o
  cerrar un turno modifica la caja real: hacerlo solo si corresponde a una
  operación real o se dispone de un entorno de prueba autorizado.
- El PDF y sus acentos se verifican al finalizar una compra real o controlada;
  revisar vista previa e impresión si hay impresora. Guardar una compra modifica
  inventario y puede afectar caja: no crear compras ficticias en producción.
  Cuando la compra sea fuera de caja, comprobar que no reduzca el efectivo de
  caja y sí se refleje en el flujo general según corresponda.
- Al crear una cuenta real/autorizada de jugador o personal, comprobar el
  diálogo de acceso temporal y el botón copiar/compartir sin enviar credenciales
  aquí. Crear cuentas modifica Auth y datos reales; no crear cuentas ficticias
  sin entorno de prueba autorizado.
- No dar por implementados el nuevo permiso de costo ni la seguridad de la
  nueva política: la integración y el despliegue de protección siguen
  pendientes, aunque el código local fue incluido en la APK posterior.
  Tampoco simular desconexiones con operaciones reales
  pendientes. Registrar dispositivo, rol, pasos, resultado esperado/obtenido y
  captura sin datos sensibles para cada problema.

## Prioridad confirmada: continuar roles antes de Retas y Training

- El usuario pidió no perder el punto anterior: terminar primero los roles de
  personal. El commit `3307c0f` es del 30/11 y deja como prioridad Mesero,
  Cajero y Encargado; `956b151` es del 3/12 y adelanta Compras e Inventario.
  No atribuir un commit al 2/12 sin evidencia.
- Continuar por Inventario: permiso propio de creación/edición y separación de
  consulta de costos, con protección real en servidor, auditoría y pruebas.
  Después, permisos granulares de Jugadores y Configuración; verificar también
  Caja y turnos por separado de Informes y las pruebas físicas de cada rol.
  Compras y las tres acciones de Inventario ya implementadas localmente no
  deben repetirse sin motivo.
- Revisión inicial de costos: la política local actual permite a perfiles de
  Inventario/Compras/Informes consultar filas de `products`; esa consulta
  incluye `cost`. Ocultar el costo solo en la pantalla no lo protegería.
  Hay que sustituir las lecturas necesarias por respuestas autorizadas y
  revisar las dependencias de Compras antes de restringir la tabla; preservar
  compatibilidad y no habilitar el nuevo permiso sin guards y pruebas.
- El usuario confirmó el orden **roles primero**. También confirmó que quien
  tenga permiso para registrar compras puede consultar el costo anterior en
  Compras, aunque no tenga el permiso de ver costos de Inventario. No extender
  esa excepción a otros permisos de Compras sin comprobar su necesidad.
- **Avance de costos, todavía no funcional ni activado:** se preparó
  `read_staff_product_catalog` en el SQL parcial. La prueba PGlite ejercita
  permisos y revocación, cuentas inactivas, cambio obligatorio de contraseña,
  aislamiento por billar, paginación y separación de costos entre Inventario,
  registro de Compras y gestión de proveedores. La función permanece sin
  `EXECUTE` para `anon` y `authenticated`; la prueba lo concede únicamente en
  su base aislada. El cliente instalado aún no la usa y la tabla sigue permitiendo la
  lectura directa de costos: **no se ha conseguido aún la privacidad de costos**.
  Falta integrar el permiso en cliente y servidor, migrar
  todas las lecturas dependientes, restringir la tabla y probar compatibilidad
  y accesos directos antes de activar o desplegar. El permiso antiguo
  `purchases` conserva acceso de registro por compatibilidad. Se regeneró el
  instalador agrupado; pasaron las pruebas PGlite de inventario y de rollback
  y preservación de datos del instalador. El instalador sigue siendo exclusivo
  para proyectos sin cuentas de personal y no se aplicó al servidor.
- **Preparación del cliente:** los repositorios de Inventario y Compras tienen
  una ruta de catálogo protegido detrás de `STAFF_PROTECTED_PRODUCT_CATALOG`,
  desactivada por defecto; no habilitarla hasta completar la transición.
  Los costos no disponibles se conservan como ausentes, no como cero; intentar
  usarlos como costo numérico o guardar ese producto produce error explícito.
  En Compras, si no hay costo anterior, se pide capturar uno válido antes de
  confirmar y no se presenta un total falso. El catálogo del personal ya no
  muestra como existencia el cero usado internamente por el adaptador.
  Pasaron 31 casos Flutter de repositorios y un flujo integrado, incluyendo
  paginación, revocación, cambio de sesión y compra sin costo anterior.
  El análisis dirigido de Inventario y Compras pasó sin diagnósticos.
  La ruta normal sigue usando la tabla existente: la protección no está activada.
- **Borrador de cierre de tabla:** `staff_product_cost_protection_partial.sql`
  restringe la lectura directa a administradores y habilita el catálogo para
  personal. Se probó únicamente en PGlite: aislamiento, costo según permisos,
  venta, ajuste y acceso del administrador. **No desplegarlo solo:** rompería
  clientes anteriores. Falta integrar `inventory_view_cost` en alta, edición,
  plantillas, validaciones y UI; verificar dependencias y acceso directo con
  todas las políticas reales; preparar migración incremental y coordinación
  con versiones instaladas. Reaplicar `staff_inventory_guards_partial.sql`
  después del cierre reabriría la política: la migración final debe evitarlo.
- Después de los pendientes de roles, continuar el Kardex de inventario inicial
  y ajustes y el restablecimiento seguro de contraseñas; no marcarlos completos
  ni aplazarlos automáticamente al día siguiente. Retas, Training y torneos
  siguen después de roles. Los cambios de SQL/Edge requieren revisión y
  autorización antes de tocar el servidor real.

## Continuación del 4/12/2026: pruebas y diagnóstico

- **Acceso de personal:** cada encargado, cajero o mesero usa el nombre de
  usuario asignado y su contraseña en «Correo o usuario». No necesita correo:
  la app transforma el usuario en una dirección interna de autenticación.
  La contraseña temporal se entrega manualmente y exige cambio al iniciar.
  El ingreso del jugador sigue siendo con correo.
- **Pruebas previas:** pasaron 10 casos Flutter de administración de personal,
  inicio de sesión, cambio de contraseña, creación y sincronización de stock;
  13 casos Node del cambio de contraseña y alta recuperable; y dos suites
  PGlite de guard y conciliación. Se utilizó la copia PGlite aislada, sin
  modificar el `node_modules` incompleto del proyecto. El primer intento Node
  falló por omitir `--experimental-strip-types` y por ese paquete incompleto;
  se corrigió el comando y se repitió como se indica.
- **Análisis:** la instalación compartida de Flutter tenía archivos ausentes
  en `bin/cache/pkg/sky_engine/lib`, incluidos partes de `dart:ui` y
  `dart:async`; por eso el analizador no resolvía símbolos básicos. Se descargó
  el `sky_engine.zip` oficial de la misma revisión de motor a la carpeta de
  sesión y se generó una configuración de paquetes aislada, sin modificar el
  SDK compartido. Con ella, los cinco archivos Flutter de este corte pasaron
  `dart analyze` sin diagnósticos; se corrigieron una advertencia y un lint.
  Después se restauraron 17 archivos faltantes de la misma revisión oficial,
  sin reemplazar archivos existentes, y `flutter analyze --no-pub` normal
  pasó para esos cinco archivos sin diagnósticos. No implica que se haya
  analizado todo el proyecto.
- **Kardex, avance parcial:** la preparación SQL de conciliación registra ahora
  un ajuste con signo y costo/precio en la misma transacción del cambio de
  stock y su auditoría; no genera movimiento cuando el stock no cambia. La
  prueba PGlite verificó autorización, conflicto de revisión, ausencia de
  duplicación al reintentar y rollback si falla el movimiento. **No se ha
  desplegado**. Todavía faltan inventario inicial y ajustes normales del
  administrador, especialmente las escrituras offline y conflictos.
- **PDF de compras:** se cambiaron las fuentes estándar por las fuentes Lato
  incluidas en la app para que el comprobante pueda representar acentos; la
  fuente regular se usa también en textos que solicitaban cursiva porque el
  proyecto no incluye una variante Lato cursiva. Queda por comprobar el
  aspecto y la impresión en teléfono. La prueba integrada de personal pasó de
  nuevo sin los avisos de Helvetica y el archivo volvió a pasar el análisis.
- **Teléfonos:** el usuario autorizó actualizar ambos sin borrar datos ni crear
  cuentas o modificar datos reales. El primer build falló porque un recurso
  preexistente de `build` era de solo lectura; el build aislado con
  `STAFF_PILOT_ENABLED=true` pasó sin modificar ni borrar el build compartido.
  `adb install -r` devolvió Success en M2004J19C y A60L; Android confirmó la
  actualización en ambos. No se desinstalaron ni borraron datos. Después, el
  usuario autorizó abrirlas con sincronización normal; Android confirmó la
  actividad principal y los procesos activos en ambos teléfonos, sin crear
  operaciones de prueba. El usuario confirmó después que ambas aplicaciones
  funcionan visualmente. Siguen pendientes las pruebas físicas de PDF y del
  ingreso y permisos de cada rol. No se desplegó SQL ni Edge.

## Pruebas físicas: observaciones y corte local del 4/12/2026

Este corte parte del commit local `956b151`. Los cambios están **sin commit ni
push**. La compilación Flutter anterior a los últimos cambios de costos se
instaló en ambos teléfonos; el SQL sigue sin desplegar. Preservar los cambios
ajenos de `.vscode/settings.json` y `supabase/.temp/cli-latest`.

1. **Existencia de promociones:** confirmado con el usuario: 12 Coca y 12
   Adobadas, usando una de cada producto por promoción, permiten 12
   promociones, no 6. El cálculo existente usa el componente limitante y la
   cantidad requerida; una prueba reproduce el ejemplo. No modificarlo para
   dividir entre la cantidad de productos distintos.
2. **Compra y overflow:** se hicieron desplazables las pestañas y flexible la
   barra del carrito en pantallas estrechas. La prueba de personal usa 320 px;
   falta comprobar en teléfono, especialmente con el carrito lleno.
3. **PDF de compra:** se espera al cierre de la vista previa antes de recargar
   la pantalla; la ruta de personal también presenta el comprobante validado.
   Prueba widget de personal aprobada con plugin de impresión simulado. Falta
   comprobar administrador y visualización/impresión reales, incluidos acentos
   después del cambio de fuente descrito en la continuación anterior.
4. **Responsable de apertura:** en caja compartida se muestra la cuenta
   autenticada y se comprueba la sesión antes y después de abrir; el servidor
   registra el UUID autenticado. No se selecciona otra persona. El flujo local
   antiguo aún permite escribir el nombre y debe revisarse por separado.
5. **Overflow en Informes/Caja:** se ajustaron las tarjetas horizontalmente;
   prueba de pantalla estrecha aprobada. Falta validación física.
6. **Compras pagadas fuera de caja:** una compra pagada cuenta en el flujo
   general, pero solo el efectivo cuyo origen es caja reduce el efectivo de
   caja; el crédito no es pago. Prueba de cálculo existente aprobada. El
   informe de personal ahora distingue las cifras de efectivo y no muestra
   desgloses que su RPC no proporciona.
7. **Kardex:** el informe de personal muestra el producto, tipo real de
   movimiento y signo; prueba widget de ajuste negativo y compra positiva
   aprobada. **Pendiente:** creación de producto con existencia inicial y
   edición de stock por administrador todavía no generan esos movimientos.
   Diseñar y probar registro transaccional local y sincronización compatible
   con conflictos antes de marcarlo completo; no inventar historial anterior
   ni confirmar remotamente movimientos de ajustes rechazados.
8. **Acceso de jugador:** el diálogo de alta muestra los datos registrados y
   contraseña temporal, con copiar o compartir manualmente mediante el menú
   nativo. No se envían automáticamente por teléfono ni correo. El diálogo se
   cierra si cambia la sesión; prueba widget aprobada.
9. **Ingreso de jugador:** usar correo y contraseña; el código sigue como
   identificador. El inicio de sesión existente ya distingue el correo del
   identificador interno de personal.
10. **Contraseñas:** no se pueden consultar las contraseñas personales
    actuales. Queda pendiente implementar y validar restablecimiento seguro de
    personal real, con cambio obligatorio y manejo de respuesta perdida.
    La acción existente `reset_player_password` requiere gestión de jugadores,
    no exclusivamente administración, y cambia primero Auth y después el
    indicador en `players`: revisar autorización y fallo entre ambas
    operaciones antes de considerarla satisfactoria. No se desplegó ninguna
    modificación de seguridad.

**Validación histórica:** pasaron 18 casos combinados de `cash_operations_test.dart`,
`player_portal_access_test.dart`, `staff_access_flow_test.dart`,
`reports_business_scope_test.dart` y `staff_purchase_report_repository_test.dart`;
después pasó de nuevo el flujo integrado de personal ampliado para Kardex.
Las pruebas registran errores esperados de Supabase sin inicializar en
escenarios locales; no son una prueba de integración contra servidor. El
análisis de cinco archivos con `flutter analyze --no-pub` falló con 224
diagnósticos, incluidos tipos básicos de Dart/Flutter no resueltos, pese a que
las pruebas compilan; investigar el entorno antes de despliegue. No dar el
análisis por aprobado. El SDK se reparó posteriormente y el análisis
dirigido pasó, como se indica en el apartado de reanudación.

**Orden histórico, reemplazado por la prioridad de reanudación:** completar Kardex de administrador y seguridad de
restablecimientos con pruebas de conflictos, autorización y fallos; realizar
las comprobaciones físicas de compras/PDF e Informes; resolver el análisis
estático. Después retomar los permisos pendientes de Inventario, Jugadores y
Configuración detallados más abajo, manteniendo cajero y encargado como roles
distintos. No instalar, desplegar, hacer commit ni push sin solicitud.

## Esperar pruebas físicas y anotaciones del usuario

- **Prueba física pendiente:** el usuario confirmó que todavía no ha probado
  los roles en los teléfonos. No dar por aprobados los flujos ni cambiar
  permisos reales, cuentas o datos de producción sin autorización.
- Al recibirlas, revisar primero cada observación y su contexto, reproducir o
  aclarar lo necesario y corregir primero los roles de personal; después
  continuar con Retas, Training y torneos según lo acordado. Validar cada
  corrección con pruebas dirigidas y actualizar este documento con resultados
  y pendientes. No repetir pruebas, instalaciones ni despliegues ya aprobados
  salvo que el cambio o un fallo nuevo lo requiera.
- Para cada incidencia, si está disponible, registrar dispositivo, rol,
  pantalla, pasos, resultado esperado y observado, y si ocurrió con o sin
  conexión. No pedir ni guardar contraseñas o datos sensibles en el documento.
- **Estado al cierre:** M2004J19C y A60L estaban conectados y la aplicación
  seguía activa en ambos. La compilación instalada tiene el piloto de personal
  activado; el usuario confirmó que Personal está visible, sin especificar el
  teléfono. La visibilidad no demuestra que todos los permisos funcionen.
  Los SQL de Retas e historial propio ya están desplegados; las pruebas
  autenticadas y la posición privada siguen pendientes.
- Preservar cuentas, datos, colas, imágenes protegidas y su respaldo. El avance
  de hoy se incluye en el commit de este corte; los cambios locales ajenos
  indicados abajo también deben conservarse.

## Solicitud confirmada: credenciales y permisos granulares (3/12/2026)

- **Contraseña temporal:** se agregó al diálogo de alta de personal `COPIAR
  ACCESO` (usuario y contraseña temporal) y `COMPARTIR` mediante el menú nativo
  del teléfono. Solo aparecen mientras la contraseña está disponible y la
  sesión administradora que recibió el resultado siga vigente. La prueba
  dirigida de gestión de personal verifica el texto copiado. El cambio está
  local; todavía no se instaló en los teléfonos.
- **Inventario:** el usuario pidió permisos separados para consulta de costos,
  ajuste manual de existencias, modificación de precio de venta,
  activar/desactivar productos y crear/editar productos.
- **Compras:** separar registro de compra, historial, gestión de proveedores,
  archivo de proveedores y condiciones/formas de pago. Registrar una compra
  sigue actualizando existencias por la compra. **No se permite anular compras.**
- **Jugadores:** separar consulta, registro, edición, desactivación, registro
  de partidas/resultados y consulta de resultados de torneos. La consulta de
  resultados completos es solo para personal que reciba ese permiso; las
  cuentas de jugadores mantienen la privacidad de sus resultados propios.
- **Informes:** conservar las cinco subcategorías independientes ya
  implementadas: Ventas, Compras, Flujo de caja, Kardex y Utilidad.
- **Configuración:** el usuario quiere edición por área para Datos del negocio,
  Impresión/tickets, Mesas y comandas, Ventas e inventario y Apariencia.
  Personal autorizado podrá crear/editar/desactivar cuentas, pero no asignar
  módulos, permisos ni plantillas; solo un administrador puede conceder o
  ampliar permisos.
- **Estado de permisos al 3/12/2026:** Compras ya está separada localmente en
  `purchases_record`, `purchases_history`, `purchases_manage_providers`,
  `purchases_archive_providers` y `purchases_payment_terms`. La pantalla
  reutiliza la UI de administración y muestra solo las pestañas/acciones
  asignadas. Sin permiso de condiciones de pago, el registro queda limitado a
  contado en efectivo a caja; no se puede anular una compra. El permiso antiguo
  `purchases` conserva acceso amplio para compatibilidad. RPC y RLS aplican las
  comprobaciones; la escritura directa de tablas sigue reservada a admin.
- **Estado de Inventario:** consulta mediante `inventory` y tres operaciones
  separadas, cada una exige además el permiso base: `inventory_adjust_stock`
  (ajuste absoluto de existencia con revisión y movimiento de Kardex),
  `inventory_change_price` (no permite precio menor al costo) y
  `inventory_toggle_products` (activar/desactivar; también permite consultar
  productos inactivos). La pantalla conserva el inventario existente y muestra
  acciones por producto según permisos. La RPC valida membresía y permiso,
  limita operaciones a productos base y registra auditoría accesible solo a
  administradores. Productos promocionales y presentaciones derivadas quedan
  excluidos de estas operaciones.
- **Pendiente de Inventario:** todavía no hay permiso ni flujo de personal para
  crear/editar productos. El permiso base sigue permitiendo consultar costo; su
  separación no está implementada. No conceder acceso adicional ni asumir que
  estas dos capacidades están listas.
- La matriz de Compras se verificó con pruebas Flutter y PGlite de permisos
  concedidos/denegados, aislamiento por billar, proveedor, condiciones de pago,
  creación/archivo, compatibilidad del permiso anterior e instalador agrupado.
  Los cambios son locales y los scripts SQL siguen siendo preparación parcial:
  no se desplegaron ni se concedieron permisos a cuentas reales.
- **Pendiente general:** subacciones de Jugadores y Configuración; conservar
  las cinco subcategorías de Informes y su RPC aislada. No activar ni desplegar
  esas opciones antes de completar sus guards.
- **Verificación del corte de Inventario:** pasó la prueba del flujo
  `staff_access_flow_test.dart` (1 caso), las cinco suites Flutter enfocadas
  (28 casos), identidad Node (8 casos) y las tres suites PGlite de Inventario,
  Compras e instalador (3 suites). Se regeneraron los SQL consolidados con
  `node supabase\\build_staff_rollout.cjs`. `dart format` se aplicó al archivo
  de Inventario.
- **Análisis pendiente:** `flutter analyze` sobre los dos archivos Flutter
  reportó 48 símbolos/types Flutter o Dart sin resolver, aunque las pruebas
  Flutter dirigidas compilaron y pasaron. No marcar el análisis estático como
  aprobado; revisarlo con el entorno/runner correcto antes del rollout.
- Los scripts SQL siguen siendo preparación local: no se desplegaron ni se
  concedieron permisos a cuentas reales. No se instaló en teléfonos. El commit
  local de este corte se registra al cerrar esta sesión; no hacer push sin que
  el usuario lo solicite. Conservar fuera del commit los cambios ajenos de
  `.vscode/settings.json` y `supabase/.temp/cli-latest`.

## Cierre del 3 de diciembre de 2026 (22:22 CST): listo para retomar mañana

- **Permisos y UI de Compras:** separadas las acciones para registrar compras,
  consultar historial, gestionar proveedores, archivar proveedores y elegir
  condiciones/formas de pago. La pantalla original se reutiliza y presenta
  solo las acciones autorizadas. Sin el permiso de condiciones, queda el flujo
  limitado de contado en efectivo a caja; cancelar compras sigue prohibido.
- **Permisos y UI de Inventario:** consulta bajo `inventory`; permisos
  independientes para ajustar existencia, modificar precio y activar/desactivar
  productos. La RPC exige permiso exacto y membresía vigente, verifica la
  revisión de stock, registra movimientos/auditoría, rechaza precio menor al
  costo y restringe las operaciones a productos base. La UI presenta acciones
  según permisos y permite listar inactivos solo con el permiso correspondiente.
- **Personal:** las plantillas y el formulario validan que cada acción dependa
  de su módulo principal y mantienen la asignación controlada por
  administrador. El flujo de alta incluye copiar/compartir credenciales
  temporales; no guardar contraseñas en este documento.
- **Corrección de interfaz:** el diálogo numérico de Inventario ya es dueño de
  su `TextEditingController`. Se corrigió el uso del controlador después de
  `dispose` durante la animación al cerrar el diálogo; el test integrado ahora
  cancela el diálogo y continúa usando la búsqueda sin errores.
- **SQL local:** `node supabase\\build_staff_rollout.cjs` regeneró
  `staff_rollout_install.sql`, `staff_purchase_reports_update.sql` y
  `staff_reports_update.sql`. La instalación agrupada mantiene las operaciones
  de personal cerradas hasta la activación explícita. No se ejecutó SQL remoto.
- **Pruebas realizadas hoy:** `flutter test` de cinco suites de Personal e
  Inventario pasó con 28 casos; el flujo de acceso también pasó en ejecución
  aislada. `node --experimental-strip-types --test
  test\\staff_identity_test.ts` pasó 8 casos. Las suites PGlite de inventario,
  compras y rollout pasaron (3/3). `dart format` y `git diff --check` pasaron.
  El paquete temporal PGlite se usó solo para la prueba y se restauró la copia
  incompleta original del workspace.
- **No aprobado:** `flutter analyze` de los archivos afectados informó 48
  errores de resolución de símbolos Flutter/Dart, pese a que las pruebas
  Flutter compilaron y pasaron. El análisis estático debe investigarse; no
  presentarlo como exitoso ni avanzar a instalación/despliegue mientras siga
  sin aclararse.
- **Sin actividad de producción:** no hubo instalación en teléfonos,
  despliegue, activación de permisos reales ni push. El commit de este trabajo
  es local; el push queda pendiente de solicitud.

### Punto exacto para continuar mañana

1. Reproducir y aclarar el resultado de `flutter analyze` con el SDK/configuración
   correcta antes de dar por cerrada la validación.
2. Implementar creación/edición de productos para personal con permiso propio,
   manteniendo existencia, precio y costos detrás de sus permisos específicos;
   diseñar guards/RPC/auditoría antes de habilitar escrituras.
3. Separar de forma segura la consulta de costos del acceso general al
   Inventario. Hoy los costos siguen disponibles con `inventory`; no conceder
   ese acceso suponiendo que ya está aislado.
4. Agregar pruebas de permisos concedidos/denegados, aislamiento por billar,
   auditoría y regresión; regenerar los SQL consolidados y volver a ejecutar
   las suites afectadas.
5. Después, continuar con los permisos pendientes de Jugadores y Configuración.
   Esperar las anotaciones de pruebas físicas del usuario antes de corregir
   UX basada en dispositivo. No instalar, desplegar ni hacer push sin petición.

## Corrección de la compilación de personal

- La primera APK de prueba del 30/11 se compiló por error sin
  `STAFF_PILOT_ENABLED=true`. Eso deshabilitó el acceso de personal y la
  gestión de personal en esa compilación; **no se había eliminado el código**
  de Mesero, Cajero ni Encargado. Fue un error de compilación/instalación,
  no una decisión de eliminar sus funcionalidades.
- Tras la autorización expresa del usuario se compiló
  `flutter build apk --debug --no-pub --dart-define=STAFF_PILOT_ENABLED=true`
  y se actualizó con `adb install -r` tanto M2004J19C como A60L, sin
  desinstalar ni borrar sus datos. Ambas apps se abrieron; en los logs de sus
  nuevos procesos se confirmó la inicialización de servicios y no se observó
  timeout ni excepción fatal en la comprobación inicial. No se modificaron
  SQL, cuentas ni permisos durante esta corrección.
- El APK incluye ambas arquitecturas. Pasaron ocho pruebas de acceso y gestión
  de personal con la configuración predeterminada y, con el piloto activado,
  la prueba de creación/recuperación/edición/desactivación en fixture aislado.
  Un primer intento ejecutó también con el piloto activado una prueba que
  exige explícitamente el piloto desactivado; falló por esa configuración y
  porque el fixture de esa prueba no inicializa Supabase. Se ejecutó de nuevo
  con su configuración esperada y pasó. No interpretar ese fallo como una
  prueba física del dispositivo.
- El usuario confirmó que la gestión de personal está **visible** tras la
  corrección; no indicó en cuál teléfono. Quedan pendientes la comprobación
  del formulario en ambos dispositivos y el acceso y permisos efectivos de
  cada rol con cuentas de prueba. Continuar con el punto de roles siguiente y
  no volver a compilar el APK de prueba de personal sin el flag. Se verificaron
  los 22 recursos originales y su respaldo: intactos.

## Punto de reanudación: terminar roles primero

El usuario indicó que el siguiente trabajo debe ser **terminar la parte de los
roles** y después volver a Retas, Training y torneos. Esta sección y el último
corte de servidor prevalecen sobre los puntos de reanudación históricos.

1. **Revisar el estado vigente de roles antes de cambiarlo.** Partir del corte
   «Cajero, Encargado y cobro aislado» y de las decisiones funcionales ya
   acordadas. Mesero, Cajero y Encargado son recomendaciones distintas y
   configurables, no límites rígidos; modificar una plantilla no cambia
   cuentas existentes. Conservar las pantallas originales de administración
   y habilitar únicamente las acciones autorizadas, sin crear UI alternativa.
2. **Comprobar el acceso del piloto en la compilación corregida.** La primera
   APK omitía el flag, pero la instalada ahora sí se compiló con
   `--dart-define=STAFF_PILOT_ENABLED=true`. Confirmar en los dispositivos
   el formulario y el acceso efectivo de personal; el arranque por sí solo no
   los valida. No habilitar permisos ni desplegar cambios por suposición.
3. **Completar las comprobaciones físicas de permisos.** Revisar Mesero en
   Mesas, Comandas y Cuenta personal: abrir/anotar lo propio, sin cobro ni
   acceso a cuentas ajenas por defecto. Verificar por separado Cajero y
   Encargado, sus permisos de cobro/visibilidad y que solo Encargado tenga la
   recomendación de registrar jugadores. El administrador puede configurar
   permisos adicionales. Probar también el formulario de plantillas y su
   confirmación sin modificar cuentas existentes por accidente. Reproducir e
   investigar el rechazo de sesión del formulario solo si vuelve a aparecer.
4. **Revisar lo que falte para terminar roles**, incluida Caja y turnos:
   `cash_operations` es independiente de los informes y actualmente no está
   en `pilotModules`; Informes de caja es consulta. Contrastar código,
   permisos remotos y decisiones documentadas antes de definir cambios o
   habilitar acciones. Las pruebas físicas de apertura/consumo offline,
   reconexión, recuperación de cobro y ajuste tardío también siguen pendientes
   donde correspondan. No crear ni cambiar cuentas, permisos o transacciones
   por suposición; acordar las pruebas necesarias con el usuario.
5. **Después volver al corte de jugadores:** el usuario hará después las
   pruebas de Training, Reta, partida manual e historial propio en ambos
   teléfonos. Falta también calcular de forma segura la posición propia en
   torneos sin revelar resultados ajenos. Los SQL de Retas y de historial ya
   están desplegados: no volver a ejecutarlos por rutina.

Referencias iniciales: `lib/features/auth/domain/staff_access.dart`,
`lib/features/auth/data/auth_access_repository.dart`,
`lib/features/auth/presentation/pages/staff_route_gate.dart`,
`lib/features/auth/presentation/widgets/staff_account_form.dart` y el corte
de roles citado abajo. `AuthAccessRepository` mantiene separadas las clases de
cuenta y verifica sesión, membresía y módulos; no confundir una recomendación
de puesto con el rol de membresía del servidor.

**Ya validado, no repetir por rutina:** el corte de roles registra sus suites
Flutter, PGlite, TypeScript, análisis y despliegues incrementales; el corte
posterior registra concurrencia PostgreSQL y postflight de Retas/torneos.
Repetir solo las pruebas afectadas por cambios o por un fallo nuevo. No
ejecutar `staff_rollout_install.sql` ni reinstalar dependencias por rutina.

**Estado de conservación:** los cambios de código previos están en GitHub hasta
`aaa5ce6`; el avance del 30/11 se incluye en el commit de este corte.
`.vscode/settings.json` y
`supabase/.temp/cli-latest` son cambios locales ajenos: conservarlos. Los 22
recursos originales y su respaldo deben permanecer; no ejecutar limpiezas,
restauraciones masivas ni borrar colas o datos. El SHA-256 del ZIP se volvió a
verificar en este cierre y coincide con el indicado abajo. Ambos procesos de la
app seguían activos al comprobarse; faltan las pruebas físicas de roles.

## Último corte: servidor actualizado y prueba Android disponible

- El usuario confirmó que **ambos teléfonos entran a la aplicación** y autorizó
  verificar y aplicar los dos scripts incrementales si las comprobaciones eran
  satisfactorias. La aplicación de prueba permanece abierta en M2004J19C y
  A60L; se instaló sin desinstalar ni borrar datos.
- El preflight de solo lectura confirmó que el proyecto remoto es el usado por
  la app, que las columnas base y restricciones relevantes están presentes,
  que no hay identidades de jugador duplicadas ni arreglos de torneo inválidos,
  y que `has_staff_module_access` existe con permisos para `authenticated` y
  no para `anon`. Los objetos nuevos aún no existían.
- Pasaron los dos tests PGlite dirigidos de Retas y privacidad de torneos,
  ejecutados con una instalación aislada de PGlite 0.5.16 y copias idénticas
  de los SQL. El primer intento con la dependencia existente falló por faltar
  `index.cjs`; no se borró ni modificó `node_modules` del proyecto.
- Se aplicaron juntos en una sola transacción
  `supabase/player_reta_partial.sql` y
  `supabase/player_tournament_history_partial.sql` al proyecto remoto
  autorizado. No volver a aplicarlos por rutina. Sus SHA-256 al desplegar eran
  `ba92bdaef3e0ddfe2f459d631137111361a02d55df6de4676fee107216124a07`
  y `d836bdd438a0ac97fc679d90f804bebd925fc6b59a5a5d8f7a1c839cfc8581cf`,
  respectivamente.
- Postflight: están las cinco columnas nuevas, la tabla protegida de rachas,
  los tres triggers y las cuatro RPC públicas. Las cuatro RPC conceden
  ejecución a `authenticated` y no a `anon`; la función interna de rachas no
  concede ejecución a ninguno de los dos. Las cuatro rutas REST respondieron
  HTTP 401 / SQLSTATE 42501 a solicitudes anónimas. Esto no sustituye pruebas
  de las funciones con cuentas autenticadas ni pruebas de UI.
- **Pendiente después de roles:** probar con cuentas de prueba en ambos teléfonos Reta,
  Training, partida manual e historial propio de torneos; verificar recibos y
  estadísticas, aislamiento por cuenta y sincronización tras reconexión. El
  usuario indicó que hará estas pruebas después y que los datos actuales no
  son reales. No afirmar que los flujos ya fueron probados ni eliminar datos
  o solicitudes pendientes. La posición privada de torneos sigue sin
  calcularse y muestra «POSICIÓN NO DISPONIBLE»; no inventarla.
- Los dos dispositivos conectados ya tienen el cliente nuevo. El guard del
  servidor puede rechazar estadísticas enviadas por otros clientes antiguos;
  comprobar y actualizar cualquier otro dispositivo antes de usarlo para
  registrar partidas. Este corte y el siguiente se incluyen en el commit
  de documentación del 30/11.
  Los apartados históricos que indiquen SQL sin desplegar o app sin instalar
  describen el estado anterior y quedan sustituidos por este corte.

## Corte del 30 de noviembre: aplicación de prueba Android

- El usuario conectó M2004J19C y A60L y autorizó actualizar la aplicación y
  utilizar la configuración actual, indicando que la información no es real.
  La configuración apunta a un servidor no local. En esta fase inicial aún no
  se habían aplicado scripts SQL ni hecho transacciones de prueba.
- `flutter build apk --debug --no-pub` terminó correctamente; el APK contiene
  código para `arm64-v8a` y `armeabi-v7a`. Se instaló con `adb install -r` en
  ambos dispositivos, sin desinstalar ni borrar datos, y se abrió su actividad
  principal. Los procesos continuaban activos después de abrirlos.
- En ambos dispositivos se observó al menos un `TimeoutException` de ocho
  segundos durante la verificación inicial de cuenta; en el M2004J19C los
  servicios de la app se inicializaron. Un sondeo desde la PC recibió HTTP 401
  del endpoint de salud sin credenciales tras unos 19 segundos. Eso no
  identifica la causa ni demuestra que el acceso autenticado funcione. Verificar
  en pantalla si la cuenta llegó a abrir y, de ser necesario, usar Reintentar.
  No se ha comprobado el funcionamiento completo de los módulos.
- En esta fase inicial, el historial privado de torneos, las Retas y la
  sincronización nueva de partidas manuales dependían de RPC aún no
  desplegadas. El corte superior documenta su despliegue posterior y las
  pruebas que faltan. La posición privada sigue sin calcularse.
- La compilación reveló archivos faltantes de las dependencias `printing
  5.15.0`, `image 4.9.1`, `win32 5.15.0`, `cupertino_icons 1.0.9` y `jni
  1.0.0`. Se restauraron solo los seis archivos ausentes desde archivos de
  paquetes oficiales cuyo SHA-256 coincide con `pubspec.lock`, sin reemplazar
  archivos existentes. También se retiró el atributo de solo lectura de 19
  **copias generadas** idénticas a los originales en `build`, porque impedía
  recompilar; no se modificaron los originales protegidos.
- Se verificaron nuevamente los 22 recursos originales y su ZIP: coinciden y
  los originales siguen en solo lectura. El ZIP no está en GitHub. El trabajo
  de código previo sigue en los commits subidos el día anterior. Persisten
  los cambios locales ajenos
  en `.vscode/settings.json` y `supabase/.temp/cli-latest`: no descartarlos.
- No se tiene acceso al porcentaje de créditos desde esta sesión.

## Protección de recursos y respaldo para reanudar

- Los 22 recursos recuperados siguen presentes y coinciden con los hashes del
  índice Git. Se creó una copia independiente, sin sobrescribir ninguna
  existente, en
  `D:\ProyectosCursoyMas\Flutter_Projects\Proyectos_Personales\app_integral_complete_respaldo_recursos_2026-11-29.zip`.
  Se comprobó el ZIP completo y se comparó cada archivo con su original.
  SHA-256 del ZIP:
  `10597CFC733A52A5353D1877DF8688942CAE08ACE19CCEF8349A2F3378CA67D6`.
- Se activó el atributo de Windows **solo lectura** en los 22 recursos y en
  el ZIP. Una prueba independiente confirmó que Windows rechazó el borrado
  normal de un archivo temporal con ese atributo. Esto dificulta borrados
  accidentales, pero no impide borrados forzados, cambios de atributos,
  eliminación de la carpeta o pérdida del disco. No se conoce la causa de la
  desaparición anterior y no puede garantizarse que no vuelva a ocurrir.
- El respaldo refleja las versiones recuperadas en este corte; no se actualiza
  automáticamente y no debe usarse para reemplazar cambios posteriores.
  Si falta un recurso, comprobar primero el ZIP y su SHA-256, recuperar
  únicamente el archivo ausente sin sobrescribir otros, y verificar su hash
  Git contra el índice. No borrar el respaldo ni usar limpieza o restauración
  masiva. Si se necesita editar legítimamente un recurso protegido, quitar
  solo su atributo de solo lectura y acordar un nuevo respaldo antes de
  reemplazarlo; el atributo no se conserva necesariamente al copiar archivos.
- El trabajo acumulado se guardó en Git y se subió a `origin/master`; esto no
  instaló ni desplegó la aplicación. La configuración local
  `.vscode/settings.json` y el archivo temporal `supabase/.temp/cli-latest`
  quedan fuera del commit, conservados
  en el árbol de trabajo. El ZIP de recursos es independiente del commit.
  Continuar mañana con los pendientes de la sección de reanudación; no repetir
  la recuperación si los recursos siguen intactos.

## Recuperación posterior de recursos

- Por solicitud expresa del usuario se recuperaron los 22 archivos faltantes:
  15 imágenes de bolas, dos logos, dos fuentes Lato, dos iconos foreground
  Android y el icono de 1024 px de macOS. Ningún archivo existente se
  sobrescribió. Los hashes Git de los 22 coinciden con el índice.
- Los 19 archivos disponibles en los objetos locales de Git se restauraron
  desde el índice. Los dos logos se recuperaron del APK instalado del
  M2004J19C y coinciden con el objeto `33491c26fdd479a7779b84ceef70fab1fe41076e`;
  ese objeto faltante se incorporó de nuevo a Git. El icono macOS se recuperó
  del repositorio remoto como objeto
  `82b6f9d9a33e198f5747104729e1fcef999772a5`.
- La descarga del objeto activó un mantenimiento automático de Git que informó
  un fallo de repack por el objeto del logo entonces ausente; después se
  recuperó ese objeto. No se ha realizado una comprobación completa de
  integridad del repositorio. La causa de la desaparición de los recursos
  sigue sin conocerse; no volver a borrarlos ni restaurar cambios masivamente.
- No se modificó producción, no se instaló la aplicación y no se retomaron
  otros pendientes durante esta recuperación.

## Reanudación anterior del 29 de noviembre (histórica)

El punto de reanudación vigente está al principio del documento. Los pasos de
este apartado reflejan el estado del 29 de noviembre; no repetirlos si ya se
realizaron en los cortes posteriores.

1. **Conservar el trabajo actual.** El trabajo acumulado quedó en un commit
   de respaldo subido a `origin/master`; revisar `git status` para detectar
   lo que quede fuera y cambios posteriores. No ejecutar `git clean`,
   restauraciones masivas, resets
   ni reemplazar archivos desde Git. Revisar cada cambio antes de tocarlo.
2. **No borrar información.** El usuario indicó que aún no hay estadísticas
   que deban conservarse, pero eso no autoriza eliminar tablas, historial,
   archivos o datos existentes. `match_results`, los registros anteriores,
   los recursos restaurados y las solicitudes pendientes deben permanecer.
   No reclasificar partidas históricas por suposición.
3. **Mantener las decisiones funcionales:** Retas requieren confirmación en
   línea; Training no suma estadísticas; el registro manual entre dos
   jugadores se mantiene y puede guardarse sin conexión. Cajero y Encargado
   son roles distintos con permisos configurables y se reutilizan las
   pantallas originales de administración. No volver a crear el módulo
   intermedio Partidas.
4. **Concurrencia PostgreSQL probada localmente:** el 29 de noviembre pasó
   tres veces `test/player_match_postgres_concurrency_test.cjs` en PostgreSQL
   17.12 aislado, con conexiones separadas. Comprueba Retas simultáneas,
   UUID repetidos, Reta y partida manual simultáneas, partidas manuales con
   jugadores invertidos, totales, rachas, rollback y rechazo del guard ante
   escritura directa de estadísticas. El esquema y permisos del test son
   mínimos y no sustituyen la comprobación de RLS ni del esquema real.
5. **Siguiente trabajo real:** conservar los recursos recuperados indicados
   arriba e investigar con el usuario si vuelven a desaparecer. Completar el
   cálculo seguro de la posición propia en torneos: el portal indica
   «POSICIÓN NO DISPONIBLE» y no debe mostrar resultados ni identidades de
   otros participantes. El usuario eligió el marcador de torneo existente,
   no reportes desde cada cuenta.
6. **Antes de instalar o desplegar:** completar la compatibilidad de clientes y
   planificar la actualización coordinada de app y servidor. El historial propio
   de torneos está preparado localmente, pero su RPC y las de Retas siguen sin
   desplegar. La versión instalada observada no muestra los marcadores de las
   RPC ni de las nuevas colas. El guard preparado rechazaría clientes antiguos
   que envían agregados directamente. Solicitar autorización antes de modificar
   producción y verificar concesiones y flujos después. No volver a ejecutar
   scripts históricos de personal.
7. **Finalmente:** comprobar la UI y los flujos en A60L y M2004J19C e
   instalar/publicar solo cuando corresponda. No se ha hecho en este corte ni
   se han creado transacciones reales de prueba.

### Archivos y pruebas de este corte

- Implementación principal: `lib/features/games/data/repositories/reta_repository.dart`,
  `lib/features/games/presentation/providers/game_provider.dart`,
  `lib/features/players/data/repositories/match_repository.dart`,
  `lib/features/players/data/repositories/manual_match_sync.dart`,
  `lib/features/players/data/repositories/player_repository.dart`,
  `lib/core/services/sync_service.dart`, `lib/core/database/database_helper.dart`
  y `supabase/player_reta_partial.sql`. No descartar estos repositorios ni sus
  pruebas. El historial propio
  de torneos agrega `supabase/player_tournament_history_partial.sql`,
  `test/player_tournament_history_test.cjs` y
  `test/player_tournament_history_repository_test.dart`.
- SQLite está en **v64**: `pending_player_retas` protege el reintento de Reta
  y `pending_manual_matches` conserva las partidas manuales pendientes. Las
  colas se aíslan por cuenta/billar; no borrarlas para «arreglar» sincronización.
  Las partidas manuales esperan a que ambos jugadores tengan identidad remota.
- Una ejecución dirigida anterior terminó con **14 pruebas Flutter aprobadas**:
  `manual_match_sync_test.dart`, `manual_match_migration_test.dart`,
  `player_manual_cache_test.dart`, `player_reta_migration_test.dart`,
  `reta_repository_test.dart`, `game_provider_test.dart` y
  `player_portal_access_test.dart`. También pasó `node --test
  test\player_reta_test.cjs`, el análisis Dart de los archivos afectados y
  cuatro pruebas de acceso/inicio. Una ejecución anterior de regresión de
  migraciones y flujos completó 47 pruebas. No se ejecutó la suite completa.
  Repetir pruebas relevantes si se cambian esas partes, no por rutina.
- Se repararon archivos ausentes de caché del SDK/dependencias tras verificar
  hashes; las pruebas finales citadas ya pasaron. Si aparecen nuevos errores
  de caché, distinguirlos de fallos del proyecto y verificar el origen antes
  de restaurar únicamente los archivos faltantes.
- El 29 de noviembre se inició Docker Desktop y se ejecutó el test PostgreSQL
  tres veces con éxito en un contenedor dedicado sin red ni montajes. La primera
  ejecución reveló un dato inválido en el test (motivo de victoria en una
  derrota), que se corrigió; también se comprobó el mensaje específico del
  guard y el rollback. Se verificó que no quedaran bases temporales y se
  eliminaron únicamente los dos contenedores creados para la prueba. El Supabase
  local existente y producción no se utilizaron como base de prueba.
- En esta reanudación la prueba PGlite inicialmente no pudo cargar por faltar
  `node_modules\@electric-sql\pglite\dist\index.cjs`. Después pasó usando el
  paquete 0.5.16 ya disponible en la caché aislada de la sesión, sin modificar
  `node_modules`. El test PostgreSQL volvió a pasar con comprobaciones de
  concesiones: `authenticated` puede ejecutar las tres RPC públicas; `anon`
  no puede, y ninguno de ambos puede ejecutar el cálculo interno ni leer la
  tabla de bases de racha. Esto valida el esquema de prueba, no producción.
- El preflight remoto de solo lectura confirmó columnas, tipos, restricciones
  e índices relevantes; `has_staff_module_access` existe y concede ejecución
  a `authenticated`, no a `anon`. No existen aún las RPC nuevas ni la tabla de
  bases de racha. `match_results` tiene RLS activo: aunque hay políticas
  permisivas amplias, se combinan con políticas restrictivas que exigen cuenta
  administradora y pertenencia administrativa al billar.
- El usuario confirmó `administrador=partidas`: el administrador agrega
  estadísticas registrando partidas, no editando números de estadísticas.
  Las políticas actuales permiten al administrador escribir directamente en
  `match_results`. El SQL local ahora protege resultados nuevos etiquetados
  `reta` o `manual` contra inserción, modificación y eliminación directas de
  los roles de aplicación; el registro autorizado sigue mediante las RPC.
  Los registros anteriores sin etiqueta mantienen su comportamiento. También
  impide eliminar físicamente jugadores con partidas confirmadas, para evitar
  que las claves foráneas borren resultados por cascada; el flujo existente de
  la app los archiva. No hay todavía una operación de corrección de esos
  resultados confirmados. No borrar ni reclasificar historial por suposición.
- La prueba PostgreSQL aislada detectó primero que la cascada pasaba por alto
  el guard de resultados; tras añadir la protección del jugador volvió a pasar
  con claves foráneas como las remotas, incluyendo eliminación de un jugador
  sin partidas dentro de una transacción revertida. PGlite pasó con el SQL
  aplicado dos veces y comprobó el rechazo de cambios directos y la conservación
  del comportamiento de resultados anteriores. No se modificó producción.
- Torneos ya permite en su marcador sumar una partida al jugador ganador y
  seleccionar el método: normal, Golden Break, Break & Run, combinación,
  faltas o bola 8 anticipada del rival; se puede deshacer la última partida.
  Los puntos y métodos se guardan en `billar_tournaments.matches` y el detalle
  calcula el historial a partir de ellos. El usuario confirmó `marcador_actual`:
  no crear un flujo de reporte desde la cuenta de cada jugador. El preflight de
  solo lectura muestra que las políticas remotas de torneos exigen acceso
  administrativo/de gestión; la consulta directa del portal de jugador no
  demuestra acceso a su propio historial y puede mostrarlo vacío. El usuario
  confirmó `historial_torneos=propio`: mostrar solo sus resultados y estadísticas,
  sin exponer información financiera ni resultados de otros participantes.
- Se preparó la RPC local `list_own_tournament_history`, filtrada por identidad
  y billar, que entrega solo enfrentamientos propios y oculta identidades,
  métodos del rival y finanzas. La app la usa únicamente en el portal de jugador;
  no guarda su respuesta parcial en la caché administrativa. La posición aparece
  como «POSICIÓN NO DISPONIBLE»: calcularla requiere el cuadro completo, que no
  se entrega al jugador. No inventar la posición; queda pendiente calcularla
  de forma segura en servidor si se quiere mostrar. La RPC no está desplegada.
- Validación de este corte: pasaron 20 pruebas Flutter dirigidas de historial,
  marcador, portal y reintento de Reta con `--no-test-assets`, usando copias
  temporales de dependencias verificadas por hash. Pasaron PGlite para privacidad
  de torneos, idempotencia y protección de partidas, y PostgreSQL real para
  concurrencia, concesiones y protección contra cascadas. El análisis Dart de
  repositorio, dominio y pruebas de torneos pasó; al incluir `player_detail_page`
  el analizador informó tres errores de resolución, aunque la prueba del portal
  compiló y pasó. No se ejecutó la suite completa.
- Tras añadir la validación de respuestas incompletas, volvieron a pasar 18
  pruebas dirigidas de historial y dominio de torneos con `--no-test-assets`;
  el análisis Dart de esos archivos y pruebas no informó errores. No se
  repitieron todas las pruebas anteriores después de ese cambio.
- Con autorización del usuario se restauró solo el snapshot AOT faltante del SDK
  Dart desde la caché del motor, verificando SHA-256 y sin reemplazar archivos.
  La ejecución normal de Flutter quedó bloqueada durante la preparación de
  assets; `--no-test-assets` permitió las pruebas dirigidas. La caché compartida
  también carecía de archivos de `printing` e `image`; se usaron copias aisladas
  verificadas con `pubspec.lock`, sin reparar ni sobrescribir esas cachés.
- Solo estaba conectado el dispositivo M2004J19C. La app instalada indica
  versión 2.0.0+1 y última actualización el 22/11; su `kernel_blob.bin` contiene
  marcadores de tablas existentes, pero no los nombres de las RPC ni las colas
  nuevas. Esto indica una compilación anterior, no identifica su código exacto.
  A60L no estaba conectado. No se instaló ni modificó ninguna app o dato.
- **Estado observado al cierre anterior (ya recuperados según el corte
  superior):** Git mostraba eliminaciones de las imágenes
  de launcher Android/macOS, `assets/fonts/Lato-Bold.ttf` y `Lato-Regular.ttf`,
  todas las bolas `assets/balls/bola_1.png` a `bola_15.png` y los logos
  `assets/balls/baumar_8_personal-sf.png` y `assets/baumar_8_personal-sf.png`.
  Se comprobó que una muestra de bolas, ambos logos y ambas fuentes no existe en
  disco. Las bolas y el logo habían sido restaurados en un corte anterior; no se
  conoce la causa de su nueva ausencia. La recuperación posterior está
  documentada arriba.
- Docker Desktop quedó ejecutándose; los contenedores dedicados de prueba y sus
  bases temporales se retiraron. No detener ni borrar el Supabase local existente
  por suposición. Al cierre solo se observó conectado M2004J19C; A60L no.
  `supabase/.temp/cli-latest` figura modificado: no descartarlo por rutina.
- `git diff --check` general informó un objeto Git que no pudo leer y una
  línea vacía al final de `README.md`; no se repararon cambios ajenos. El
  `diff --check` limitado a los archivos rastreados de esta tarea pasó.

Las secciones posteriores conservan historia y decisiones anteriores: si
describen acceso, estadísticas o pendientes contradichos por este corte, manda
esta reanudación y el corte actual inmediatamente siguiente.

## Corte actual: Retas y partidas manuales, aún sin despliegue

- El usuario confirmó que no hay estadísticas anteriores que deban conservarse
  y pidió mantener el registro manual, también sin conexión. No se borraron
  datos ni se reiniciaron estadísticas.

- El portal del jugador ya abre Retas / Training. Training no registra
  estadísticas; Reta registra cada partida únicamente tras confirmación remota.
  El detalle propio muestra el historial nuevo y métodos de victoria; no se
  borraron ni reclasificaron los registros históricos.
- `supabase/player_reta_partial.sql` prepara RPCs para registrar y consultar
  retas del jugador autenticado. Cada registro usa un UUID idempotente y una
  transacción que guarda `match_results` y actualiza `players`. La identidad se
  deriva de la sesión, sin conceder escritura directa a las tablas. El archivo
  **no se ha aplicado en producción**.
- SQLite v63 agrega `pending_player_retas`, aislada por cuenta y billar. La
  solicitud se conserva antes del envío y se reintenta con el mismo UUID si se
  pierde la respuesta; el marcador no avanza sin confirmación. Al volver del
  juego, la selección vuelve a resolver cualquier solicitud pendiente antes de
  permitir otra Reta. Un fallo al guardar localmente se informa: en ese caso
  salir puede perder el resultado que aún solo está en memoria.
- El registro manual se conserva en Jugadores, sin restaurar el módulo
  intermedio Partidas. SQLite v64 guarda partida, estadísticas locales y
  `pending_manual_matches` en una transacción. La sincronización espera a que
  ambos jugadores tengan identidad en la nube, congela la solicitud y usa el
  mismo UUID tras una respuesta perdida. Las estadísticas locales pendientes
  no se reemplazan al refrescar jugadores. Se conserva la fecha original y
  los empates se registran como tales. Al iniciar o recuperar una sesión de
  encargado anterior se programa también el reintento de pendientes.
- El SQL incremental preparado agrega un registro manual transaccional y
  bloquea actualizaciones directas de estadísticas desde clientes. El envío
  normal de perfiles ya no incluye esos agregados. Las escrituras confirmadas
  de Retas y partidas manuales bloquean las filas de jugadores; una respuesta
  manual ya confirmada puede recuperarse aun si después se retiró el permiso.
  Las rachas se recalculan en orden de fecha, incluyendo partidas manuales
  registradas sin conexión que llegan después de otras partidas.
  Los clientes antiguos que intenten enviar agregados serán rechazados: deben
  actualizarse junto con el despliegue, no seguir usándose para registrar.
- Validación local: 47 pruebas Flutter de los flujos y migraciones afectadas
  pasaron; también pasaron las pruebas dirigidas de caché y registro manual,
  la prueba PGlite de las RPC y `dart analyze` de los archivos afectados.
  Incluyen reapertura de la cola, pérdida de respuesta, rollback, permisos y
  rechazo de estadísticas obsoletas. La prueba adicional de acceso de personal
  y otras pruebas de inicio pasaron tras restaurar archivos ausentes de las
  cachés de Flutter verificando sus hashes. No se ejecutó la suite completa.
- **Pendiente antes de desplegar:** validar concurrencia real con PostgreSQL
  (PGlite no demuestra bloqueos entre conexiones); Docker no estaba disponible
  y no se encontró un servidor PostgreSQL local. Revisar también el esquema,
  permisos y clientes instalados mediante preflight de solo lectura antes de
  aplicar `player_reta_partial.sql`. La consulta de metadatos de solo lectura
  ya confirmó los tipos y columnas base, incluido `match_results.is_draw`,
  que existe `has_staff_module_access` y que su EXECUTE está concedido a
  `authenticated` y revocado a `anon`; faltan las verificaciones finales de
  compatibilidad de clientes y los permisos de las nuevas RPC tras desplegar.
  No repetir despliegues históricos de personal.
- No se instaló ni publicó la aplicación, no se probaron estas modificaciones
  en A60L/M2004J19C y no se crearon ni modificaron datos reales de prueba.

## Diagnóstico anterior de Retas / Training (histórico)

- Los dispositivos A60L y M2004J19C están conectados, pero aún no se ha
  comprobado esta versión en ellos ni se ha instalado o publicado la app.
- El corte anterior no demuestra el flujo real del jugador: el portal de jugador
  solo muestra su registro y estadísticas, sin acceso a Retas / Training.
- La sincronización de estadísticas tampoco está garantizada: la política de
  `players` restringe la actualización a administradores/encargados, mientras
  que el guardado actual usa la actualización directa de ese repositorio y no
  informa el fallo de sincronización. Una actualización local puede no llegar
  a la nube y la recarga remota puede sobrescribirla. El dato de bola 8 tampoco
  se incluye en el mapa de sincronización actual. No dar por cerrado este
  requisito ni usar partidas reales como prueba hasta corregirlo.
- Corrección sobre el historial: antes del cambio de Retas / Training,
  `GameProvider` llamaba a `GamesRepository.saveMatch`, que insertaba en la
  tabla SQLite existente `match_results`. Al modificar ese proveedor se quitó
  esa llamada; no se borraron la tabla, el repositorio ni sus registros. El
  flujo anterior no vinculaba los IDs de jugador en la selección, guardaba
  también Training y ocultaba los errores, por lo que no demuestra que esas
  partidas llegaran a las estadísticas del jugador ni a la nube. Recuperar el
  registro de partidas aprovechando el modelo existente, sin borrar ni
  reclasificar datos anteriores.
- Las imágenes originales de bolas y el logo se restauraron con autorización
  del usuario; el objeto Git del logo no estaba disponible, así que se recuperó
  de una compilación local y su hash Git coincide con el original.
- El usuario confirmó **confirmación en línea** para Retas e indicó que ya
  existía una forma de guardar. Mantener el registro existente y sus datos;
  no asumir que se autoriza descartar el historial o sus formas de victoria.
- Se consultaron únicamente metadatos de producción mediante Supabase CLI:
  `match_results.player1_id` y `player2_id` admiten NULL y existen las columnas
  de marcador y notas; sus políticas actuales restringen el acceso al
  administrador. `players` permite al jugador leer su perfil, pero no actualizarlo;
  no tiene columna remota `opponent_8_ball_foul`. No se escribieron datos ni se
  modificaron políticas. La conexión visual del cliente de BD no estaba activa,
  por lo que la consulta se hizo con `supabase db query --remote --read-only`.
- El acceso desde el portal y la corrección local preparada para la
  sincronización heredada se describen en el corte actual; todavía falta
  validar la concurrencia real antes de desplegar.
- No repetir despliegues ni pruebas históricas ya aprobadas salvo que cambie el
  código correspondiente. El corte siguiente describe la implementación previa,
  pero sus afirmaciones sobre acceso y sincronización quedan corregidas aquí.

## Corte previo a publicación: Retas / Training (histórico)

- En el hub de Jugadores se sustituyó el acceso intermedio «Partidas» por
  «Retas / Training» al mismo nivel que Jugadores y Torneos. La ruta abre
  directamente la selección de modalidad y tipo de juego.
- Training y Reta se activan/desactivan como estados excluyentes; el inicio se
  bloquea si ambos están desactivados. Training no actualiza estadísticas.
- El marcador conserva la selección del juego y las bolas, separa partidas de
  sets, permite sets libres o un formato manual (mejor de un número impar de
  sets, inicial 1) y partidas manuales por set (inicial 7).
- Al ganar una partida se solicita el método usado: juego normal, Golden break,
  Break & Run, combinación, faltas del rival o bola 8 anticipada del rival.
  Los botones del marcador ahora indican partida/juego, no set.
- Reta requiere que la sesión esté vinculada a un perfil de jugador. Cada
  partida ganada o perdida actualiza las estadísticas agregadas de ese jugador
  y se sincroniza mediante el repositorio existente; los métodos que ya tienen
  contador individual actualizan Golden break, Break & Run y bola 8. El modelo
  actual no conserva un historial individual de cada partida ni contadores
  separados para combinación/faltas.
- Validación de este corte: `flutter test test/game_provider_test.dart` pasó
  (5 pruebas) y `dart analyze` no encontró problemas en los siete archivos
  Dart modificados. No se instaló ni publicó la aplicación.

**Pendiente histórico antes de publicar:** comprobar en dispositivo A60L/M2004J19C la
selección de modalidad, configuración manual, marcador y estadísticas de una
Reta; confirmar también si se requiere historial detallado de cada partida o
estadísticas separadas para combinación/faltas. No repetir las pruebas focales
ya aprobadas salvo que cambie el código correspondiente.

## Corte vigente: Cajero, Encargado y cobro aislado

- Cajero y Encargado tienen recomendaciones separadas. Ambos reciben Venta
  rápida y, en Mesas, Comandas y Cuenta personal, cobrar y ver cuentas/servicios
  de otros, sin abrir ni anotar consumos. Encargado añade registro de jugadores;
  no recibe edición, archivo, renovación ni restablecimiento.
- Cuenta personal ya cobra desde la `SpecialClientPage` original. El RPC
  `record_staff_sale` valida permiso y propiedad, registra venta/inventario y
  vacía la cuenta en una transacción. SQLite v62 conserva un outbox para reintento
  con el mismo UUID y conciliación idempotente.
- Producción `lxsikbxeuktwufhmsucs`: se aplicaron los incrementales
  `staff_role_templates_operational_update.sql`,
  `staff_account_update_operational.sql`,
  `staff_account_creation_partial.sql` y `staff_sale_recording_partial.sql`.
  `player-admin` está `ACTIVE`, versión 15, `verify_jwt=true`. No se ejecutó
  `staff_rollout_install.sql`, no se modificaron membresías y no se asignaron
  permisos a cuentas existentes.
- El preflight/postflight remoto confirmó el constraint de `players_create`
  con su padre `players`, los guards de cobro/propiedad/cierre, EXECUTE para
  `authenticated` y sin EXECUTE para `anon`; sigue habiendo una cuenta de
  personal. No había ventas incompletas ni plantillas guardadas que migrar.
- Validación: seis suites Flutter dirigidas pasaron; también pasó la migración
  SQLite 61→62. Pasaron las pruebas PGlite de venta, creación de personal,
  plantillas e instalación agrupada, y 11 pruebas TypeScript de identidad y
  permisos. `dart analyze` no encontró problemas en los archivos modificados.
  Deno no está instalado; el despliegue remoto de Edge finalizó correctamente.

**Pendiente:** comprobar la UI actualizada en A60L/M2004J19C e instalar/publicar
la app móvil. Esa comprobación física no se realizó en este corte; tampoco se
crearon cuentas, plantillas ni transacciones de prueba en producción.

## Estado anterior y contexto histórico

Las secciones siguientes conservan instrucciones y bloqueos del corte del
23/11/2026. Si contradicen el corte vigente de arriba, no seguir la instrucción
antigua ni repetir despliegues ya completados. Mantener el historial y consultar
el diagnóstico remoto de solo lectura antes de futuros cambios de producción.

## PUNTO DE REANUDACION ANTERIOR

### Cierre de Mesero y Cuenta personal al 23/11/2026 (histórico)

**Todos los roles deben usar las páginas visuales originales de
administración.** La regla quedó implementada para los módulos actuales de
Mesero: no hay rutas visuales “personal”, listas paralelas ni cabeceras nuevas.
Mesas/Comandas montan `BilliardTablesPage`; Venta rápida, Inventario, Compras e
Informes montan sus páginas administrativas. Solo cambian repositorios seguros,
datos y acciones según permisos.

**Acciones remotas ya realizadas; no repetir:**

- `player-admin` se desplegó como versión 10, `ACTIVE`, `verify_jwt=true`.
- Se desplegó `staff_account_update_operational.sql`; no modificó datos por sí
  sola. Permitió guardar los permisos operativos autorizados.
- `mesero1` fue auditado en producción y conserva únicamente Mesas/Comandas
  y Cuenta personal para abrir/iniciar/anotar. No tiene cobro, vista de cuentas
  de otros ni transferencia.
- Se desplegó `staff_table_service_partial.sql`: apertura, consumo, visibilidad
  y protección de escrituras legacy.
- `staff_business_profile_rate_update.sql` amplió la lectura autenticada con
  `hourly_rate`; `authenticated` conserva EXECUTE y `anon` sigue revocado.
- Se desplegaron los incrementales de Cuenta personal:
  `staff_account_update_operational.sql`,
  `staff_role_templates_operational_update.sql` y
  `staff_personal_account_partial.sql`.
- `player-admin` quedó `ACTIVE`, versión 14, `verify_jwt=true`. Ya acepta las
  cinco acciones independientes de Cuenta personal.

**Cuenta personal ya implementada con la UI administrativa original:**

- Acciones configurables visibles en el formulario: Abrir cuenta, Anotar
  consumos, Cobrar o cerrar, Ver cuentas de otros y Pasar cuenta.
- El staff conserva `SpecialClientPage`; no se creó otra pantalla.
- Lectura, cliente, consumos y transferencia usan RPCs aisladas; no se ejecuta
  el repositorio propietario desde staff.
- La transferencia solo aparece con `personal_account_transfer`, enumera
  personal activo del mismo negocio con Cuenta personal y bloquea cuentas
  ajenas salvo permiso `view_all`.
- `staff_personal_transfer_account` conserva los consumos y cambia únicamente
  el propietario. No cobra, no crea venta ni descuenta existencias.
- En aquel corte, Cobro/cierre seguía oculto para staff mientras faltaba un
  flujo de caja aislado. Esta condición fue resuelta en el corte vigente de
  arriba; no conectar el checkout propietario.
- Producto de Cuenta personal conserva validación de precio en servidor,
  propiedad por `actor_id`, clientes activos y bloqueo de archivado con saldo.

**Prueba física real:** Mesa 9 se abrió sin conexión, se confirmó al volver la
red y mostró tarifa 60/tiempo correcto. No había productos reales, por lo que no
se inventó ni se registró consumo. La prueba física de consumo queda omitida por
ausencia de catálogo real; las pruebas aisladas de outbox/consumo ya pasan.
Los servicios de prueba de Mesa 9 y Mesa 1 no tenían consumos: ambos se cerraron
y las dos mesas quedaron libres, con `orders=[]` y `start_time=null`. Sus
borradores locales se reconcilian como cerrados al leer visibilidad fresca.

**Validación final ejecutada hoy:** la prueba PGlite de Cuenta personal y las
6 pruebas de identidad pasaron; 10 pruebas Flutter afectadas pasaron. Incluyen
propiedad, cambio de dueño, destino inválido, denegación sin `view_all`,
cinco acciones visibles y rutas sobre páginas originales. El formulario y la
página del A60L recibieron hot reload. `git diff --check` solo reporta un
aviso preexistente de línea vacía al final de `README.md`; no hay error de
espacios en los cambios de Cuenta personal.

**No repetir:** instalaciones, concurrencia PostgreSQL, despliegues de
servicio/cobro/ajuste, limpieza de Mesa 1/9, cambio de tarifa ni las pruebas
aprobadas, salvo modificar el código correspondiente.

**Estado a 23/11/2026:** Mesero y el núcleo de Cuenta personal quedaban
cerrados local y remotamente. Solo falta comprobar físicamente en A60L/M2004J19C
que el formulario y el rol muestran los permisos correctos después de
actualizar. Esta comprobación física sigue pendiente; Cajero/Encargado ya se
implementaron después, según el corte vigente.

**Bloque remoto preparado hoy para Cajero/Encargado:**
`staff_table_checkout_partial.sql`, `staff_table_late_adjustment_partial.sql`
y su dependencia `staff_table_conflict_review_partial.sql` quedaron
desplegados. Las mutaciones de cobro/ajuste siguen revocadas a `authenticated`
y `anon`; consultas de snapshot/revisión exigen permisos SQL. Cero solicitudes
de cobro y cero ajustes fueron creados. No se asignaron `charge` ni `view_all`.

Comandas no se marca ocupada al entrar o abrir su detalle: el servicio se crea
con la primera anotación de consumo. Mantener este comportamiento.

**Al retomar, continuar únicamente aquí:**

1. En A60L, abrir Personal, editar `mesero1` y comprobar que Cuenta personal
   ofrece las cinco acciones; dejar solo Abrir y Anotar, sin guardar cambios
   adicionales ni repetir los guardados ya confirmados.
2. En M2004J19C, refrescar permisos/instalar o hot reload y comprobar Cuenta
   personal: cliente, consumo y guardado; Cobrar/Pasar no deben aparecer.
3. No realizar una transferencia real si no se crea explícitamente un segundo
   personal autorizado para la prueba.
4. Tras la comprobación física, comenzar Cajero/Encargado sobre las páginas
   originales, usando el bloque de cobro ya desplegado. No desplegarlo de nuevo.

### Corte final para continuar mañana: 23/11/2026 21:49 CST

**NO REPETIR EN LA SIGUIENTE SESIÓN:**

- No reinstalar ni reconfigurar WSL, Docker, PostgreSQL, Supabase CLI, CLI de
  Node ni dependencias Flutter.
- No volver a ejecutar la concurrencia PostgreSQL de Mesas.
- No repetir limpieza ni comprobación remota de Mesa 1/Mesa 9.
- No redesplegar `staff_table_service_partial.sql`, checkout, revisión de
  conflictos ni ajuste tardío: ya están instalados.
- No volver a desplegar `staff_personal_account_partial.sql`, los dos
  incrementales de permisos ni `player-admin`: ya quedaron aplicados en esta
  sesión.
- No repetir las pruebas ya aprobadas salvo que cambie código relacionado:
  - PGlite de Cuenta personal: 1 aprobada.
  - Identidad Edge: 6 aprobadas.
  - Flutter de formulario/rutas de personal: 10 aprobadas.
- `player-admin` está `ACTIVE`, versión 14 y `verify_jwt=true`.
- `mesero1` fue auditado con billar `BILLAR_20261016_103057`; tiene Mesas,
  Comandas y Cuenta personal con abrir/anotar, sin cobro, vista total ni
  transferencia.
- A60L recibió hot reload con el código final de Cuenta personal.

**CAMBIOS LOCALES COMPLETADOS HOY:**

- `personal_account_transfer` quedó conectado en enum, parser, formulario,
  Edge, constraints SQL, adapter y la `SpecialClientPage` original.
- Cuenta personal muestra Abrir, Anotar, Cobrar/cerrar, Ver cuentas de otros y
  Pasar cuenta como acciones independientes.
- La lectura devuelve únicamente destinatarios activos, del mismo negocio y
  con acceso a Cuenta personal.
- Transferencia válida cambia `actor_id` y conserva consumos; no vende, cobra,
  cierra ni descuenta stock.
- La UI de staff aplica sus permisos: abrir/administrar clientes, anotar y
  pasar aparecen únicamente cuando corresponde.
- No se incorporó una UI paralela ni se modificó la página administrativa por
  otra pantalla.

**PRÓXIMO PASO EXACTO:**

1. Abrir el código/app ya instalado en A60L sin modificar ni redesplegar.
2. Confirmar físicamente las cinco acciones en el formulario de `mesero1`.
3. Mantener/confirmar para ese usuario solo Abrir y Anotar.
4. Abrir Cuenta personal en M2004J19C y comprobar que no muestra Cobrar ni
   Pasar; no crear datos ficticios.
5. Si esa comprobación queda bien, continuar inmediatamente con el rol
   Cajero, después Encargado, reutilizando UI y backend de cobro ya preparados.

**Advertencias existentes, no relacionadas con este avance:** `git diff --check`
reporta una línea vacía al final de `README.md`; hay avisos de compatibilidad
futura de Gradle, AGP y Kotlin al compilar. No perder tiempo corrigiéndolos salvo
que se conviertan en un bloqueo real.

### Corte al 21/11/2026 y reanudación exacta para mañana

**YA REALIZADO HOY; NO REPETIR, REINSTALAR NI VOLVER A EJECUTAR:**

- WSL 3.0.5, Ubuntu 24.04 LTS, Docker Desktop 4.100.0 y Supabase CLI 3.2.0
  quedaron instalados y verificados.
- Docker quedó integrado con WSL y se comprobó su motor con `hello-world`.
- PostgreSQL 17.12 quedó iniciado desde un proyecto Supabase local aislado,
  creado en la carpeta de sesión, sin vincular el proyecto remoto.
- `test/staff_table_postgres_concurrency_test.cjs` fue creado **y ya ejecutado
  hoy** contra PostgreSQL real. Pasó la ejecución con:
  `STAFF_POSTGRES_DB_CONTAINER=supabase_db_supabase-local`.
- Ese mismo archivo validó y cerró hoy: apertura simultánea, doble cobro,
  consumo tardío compitiendo con cobro y revocación durante el cobro. La base
  temporal se eliminó al terminar. Resultado: **1 prueba aprobada, 0 fallos**.
- Se comprobó además que, sin `STAFF_POSTGRES_DB_CONTAINER`, la prueba se omite
  de forma segura. `node --check` y `git diff --check` pasaron.
- Durante el 21/11 no se modificaron esos puntos remotos; los despliegues
  autorizados posteriores del 22/11 se registran en el corte anterior.

**AL RETOMAR MAÑANA, CONTINUAR ÚNICAMENTE AQUÍ:**

1. Comprobar el estado del contenedor existente con
   `docker ps`/`supabase status --workdir ...`; no reinstalar WSL, Docker,
   Supabase CLI ni ejecutar de nuevo la prueba PostgreSQL salvo cambio real del
   código SQL o fallo nuevo.
2. Preparar la validación física autorizada en dispositivos para trabajo sin
   conexión:
   - apertura y consumo offline;
   - volver a conectar y conservar UUID/outbox;
   - respuesta perdida seguida de recuperación del mismo cobro;
   - rechazo por revisión obsoleta con nueva consulta;
   - revisión visual de conflicto y ajuste tardío.
   No crear datos reales ni ficticios fuera de fixtures/dispositivos
   autorizados.
3. Después de validar en dispositivos, hacer el preflight de despliegue
   coordinado. Seguir sin ejecutar `staff_rollout_install.sql` ni habilitar
   permisos/roles mientras falten esas pruebas o el preflight no esté aprobado.

**Archivos locales de este corte:** `AVANCE_AISLAMIENTO.md` y
`test/staff_table_postgres_concurrency_test.cjs` quedan sin publicar.
`supabase/.temp/cli-latest` sigue siendo un cambio generado automáticamente de
la CLI (`v3.2.0`), ajeno al código funcional; no incluirlo al publicar cambios.

### Continuación: propiedad y visibilidad aisladas de Mesero

El usuario pidió terminar Mesero antes de pasar a los demás roles y continuar
con propiedad/visibilidad aisladas. No repetir diagnósticos ni pruebas anteriores
que no estén relacionadas con cambios nuevos.

1. **Listo localmente:** migración SQLite 59 crea el outbox de cobros, con
   restricción para impedir cobros pendientes simultáneos por cuenta y billar.
   La solicitud guarda UUID y payload exacto antes del RPC; ante respuesta
   perdida, usa el mismo UUID. Guarda el recibo remoto antes de aplicarlo y
   reconcilia venta, detalles, movimientos, inventario por revisión y cierre
   del servicio en una transacción local repetible. El envío y la aplicación
   bloquean mesas con conflictos de sincronización, incluso si el conflicto
   aparece después de guardar el recibo. No se imprime ni muestra éxito desde
   este repositorio.
2. **Visibilidad segura preparada localmente:** el RPC
   `staff_table_visible_tables` valida membresía activa y tipo de servicio,
   devuelve mesas libres y servicios activos propios, y revela todas las mesas
   solo con permiso explícito `*_view_all` o rol administrador. La respuesta
   incluye servicio/actor y consumos para reanudar la pantalla; la implementación
   PGlite cubre dos meseros, Cajero/Encargado con vista total, administrador,
   permisos ausentes, comandas y separación por billar. El nuevo repositorio Dart
   valida ámbito, filas, UUID y detalles. La migración SQLite 60 agrega caché de
   visibilidad por actor, negocio y tipo; solo guarda respuestas ya validadas,
   conserva fecha de consulta y ofrece lectura explícita como caché, sin convertir
   errores de red en una respuesta exitosa ni tratar datos antiguos como actuales.
   Si se revoca `view_all`, la lectura sin ese permiso filtra servicios que
   pertenecen a otros actores aunque sigan en una instantánea anterior.
3. **Contrato de permisos operativo, listo localmente:** `StaffModule` distingue
   el módulo padre de abrir, consumir, cobrar y ver todos. La carga de cuentas
   exige coincidencia padre/acción; el guard no considera suficiente un padre
   sin acción. El formulario ya asigna las acciones integradas de Mesas y
   Comandas: Mesero abre/anota servicios propios sin cobrar ni ver a otros;
   Cajero consulta/cobra los visibles sin abrir ni consumir; Encargado tiene
   la misma base de consulta/cobro. Ninguna recomendación concede traspasos,
   que siguen pendientes. Cuenta personal y otros módulos sin integración
   permanecen bloqueados. Edge/SQL validan el mismo contrato y los RPC exigen
   membresía, módulo padre y token exacto.
4. **Pantalla de servicio integrada localmente:** Mesas/Comandas de personal
   dirige a una pantalla dedicada que consulta la visibilidad autenticada,
   usa la caché solo ante errores de red reconocidos e indica su antigüedad.
   Aperturas y consumos propios usan los outboxes; servicios de otros actores
   son de solo lectura salvo el cobro autorizado y visible. El catálogo se lee
   localmente y la pantalla no llama
   `saveTableOrder`, al cierre legacy ni al cobro rápido. La prueba integrada
   valida la ruta, apertura y consumo. Se corrigió su contaminación de fixture:
   el producto de prueba del servicio se elimina antes de continuar con las
   aserciones de inventario preexistentes.
5. **Revisión de conflictos integrada localmente:** la pantalla muestra la
   revisión solo con `*_view_all`; lista aperturas rechazadas y consumos tardíos
   con sus consumos paginados. Una apertura rechazada se puede marcar revisada:
   el RPC `staff_table_review_opening_conflict` conserva `reviewed_at` y
   `reviewed_by`, mantiene el estado de conflicto y no toca la mesa. Para reintentar
   se requiere una consulta nueva y un UUID nuevo. En ese momento, los consumos
   tardíos seguían en solo consulta; el ajuste quedó integrado en los puntos 6–7.
   Se quitó la sincronización/reintento de borradores en estado
   `conflict`. PGlite valida autorización, idempotencia, lista pendiente y
   ausencia de cambios en la mesa; Flutter valida ruta, permiso y detalle.
6. **Ajuste de consumo tardío implementado localmente, todavía no desplegado:**
   `staff_table_late_adjustment_partial.sql` añade snapshot paginado, recibo
   idempotente, asociación de consumos cobrados y RPC transaccional que crea
   una venta independiente; no edita la venta original ni vuelve a cerrar la
   mesa. Consulta y mutación exigen `view_all` y `charge`; la ejecución de la
   mutación permanece revocada a `authenticated`. La prueba PGlite reinstala el
   SQL y valida permisos, revisión obsoleta, pago insuficiente, cambio de precio,
   falta de existencias, paquete y promoción, rollback, duplicados, retiro de
   los consumos de la lista pendiente y conservación de la venta original.
7. **Recuperación local del ajuste integrada:** SQLite sube a versión 61 con
   `staff_table_late_adjustment_outbox`. Guarda solicitud y UUID antes del RPC,
   persiste el recibo antes de aplicar venta, detalles, movimientos e inventario,
   y recupera una respuesta perdida con el mismo UUID. La reconciliación no
   cierra ni cambia el estado local del servicio cerrado. Si el servidor rechaza
   una revisión obsoleta, se elimina solo la solicitud cuya transacción fue
   rechazada, para consultar el snapshot nuevo; las respuestas inciertas y los
   recibos guardados se conservan. La pantalla de revisión ofrece el ajuste a
   quien tiene `view_all` y `charge`; una banda permite recuperar solicitudes
   pendientes aunque el servidor ya haya retirado el conflicto de su lista.
   Las rutas ya aceptan `charge` o `view_all`, además de abrir/consumir. No se
   imprime ticket desde este flujo.
8. **Cobro ordinario integrado localmente:** los servicios activos muestran
   `Cobrar servicio` solo con `charge`; toma un snapshot, exige que el pago cubra
   el total y usa `staff_table_checkout_outbox.dart` para persistir solicitud y
   UUID antes del RPC, guardar el recibo y reconciliar venta/inventario. Se puede
   cobrar un servicio propio o uno ajeno que el servidor hizo visible con
   `view_all`; la aplicación local no cierra ni cambia el borrador de otro
   mesero. Las solicitudes inciertas se recuperan desde una banda con el mismo
   UUID. Un rechazo transaccional conocido (`PST02`/`PST03` y errores de
   validación/autorización) libera solo esa solicitud sin recibo para volver a
   consultar y preparar otro cobro. No se usa el cierre ni el registro legacy.
9. **Verificación del formulario de roles (solo lectura):** con autorización
   expresa se inició en A60L el perfil `Administrador - A60L`, conservando los
   datos. DTD confirmó `HomePage` y la identidad visible `Administrador`, sin
   errores de ejecución. El usuario abrió `CONFIGURACIÓN > Personal`; el árbol
   Flutter confirma la lista de personal y el botón `AGREGAR USUARIO`, también
   sin errores. En el formulario abierto se ven las recomendaciones Mesero,
   Cajero, Encargado y Administrador, la sección `ROLES GUARDADOS` con
   `CARGAR ROLES GUARDADOS`, y los módulos disponibles; no se modificaron
   campos ni se guardó una cuenta o plantilla. No se registraron errores de
   ejecución. La carga de personal mostró `La sesión cambió`; al tocar
   `CARGAR ROLES GUARDADOS`, la UI mostró
   `La sesión o el billar cambió. Vuelve a abrir el formulario.` El formulario
   permaneció abierto y no se guardó ninguna cuenta o plantilla. Esto confirma
   un rechazo del guard de sesión, no que la sesión o el billar hayan cambiado
   realmente; revisar el guard si se repite. El usuario cerró y volvió a abrir
   el formulario sin guardar; reportó que tardó bastante. El segundo intento de
   `CARGAR ROLES GUARDADOS` completó y el árbol mostró `No hay roles guardados.`,
   sin errores de ejecución. Esto confirma la carga remota de la lista vacía;
   no se guardó una cuenta ni plantilla. La causa del primer rechazo queda sin
   determinarse y debe revisarse si se repite. El perfil no habilita Flutter
   Driver y no hay una ventana de espejo para manejar el teléfono desde aquí.
   La migración SQL ya está aplicada, pero todavía no existe ninguna plantilla
   remota.
10. **Concurrencia real completada localmente:** quedó preparado un entorno
    PostgreSQL aislado para no usar producción. El servidor serializa
    correctamente dos aperturas simultáneas (una activa y un conflicto), dos
    cobros simultáneos (una venta y un rechazo sin duplicar stock), el consumo
    que compite con el cobro (venta con consumo tardío o rechazo por revisión)
    y una revocación que ocurre durante el cobro (la transacción autorizada
    termina y la actualización posterior revoca al actor). Queda pendiente la
    prueba física autorizada en dispositivos sin conexión y la experiencia de
    recuperación de cobro/ajuste; no desplegar ni habilitar RPC/roles antes de
    completar esas verificaciones y el preflight coordinado.

**Preparación del entorno aislado (reanudación actual):** WSL 3.0.5, kernel
6.18.58 y Ubuntu 24.04 LTS quedaron instalados y verificados. Docker Desktop
4.100.0 quedó integrado con WSL; su motor y `hello-world` funcionan tanto desde
Windows como desde Ubuntu. Supabase CLI 3.2.0 levanta PostgreSQL 17.12 local
en una configuración exclusiva de la carpeta de sesión, sin vincular ni
modificar el proyecto remoto. No se ingresaron credenciales de Docker ni se
inició sesión en esa aplicación.

La prueba persistente
`test/staff_table_postgres_concurrency_test.cjs` crea una base temporal, instala
los SQL preparados y ejecuta sesiones `psql` simultáneas reales. Se salta
fuera del entorno aislado si no se define `STAFF_POSTGRES_DB_CONTAINER`.
Pasó en PostgreSQL 17.12 y eliminó su base temporal al terminar. **Siguiente
paso:** validar en dispositivos autorizados la recuperación sin conexión del
cobro/ajuste y la experiencia de conflictos, sin repetir las pruebas PGlite ni
las carreras ya verificadas en PostgreSQL real.

**Código validado y publicado (19/11/26, `2d12b24`):** se publicó en
`origin/master` el conjunto de código, SQL, pruebas y documentación relacionada
(95 rutas), sin incluir `supabase/.temp/cli-latest`. El snapshot de cobro ahora
exige que el actor sea dueño del servicio o tenga `*_view_all`; una prueba
regresión confirma que cobrar sin visibilidad total no permite leer el snapshot
de otro actor. La prueba de migración SQLite espera la versión vigente 61.
**Esto solo publica código en GitHub:** no desplegó los RPC de servicio ni
habilitó permisos o cuentas; sus revocaciones siguen intactas.

Validación: **73 pruebas Flutter** en 26 archivos, **8 pruebas Node** en 7
archivos y **17 pruebas Deno** pasaron; `deno check` pasó para cuatro archivos de
`player-admin`. Los 61 archivos Dart modificados están formateados y
`git diff --check` pasó. El análisis global encontró dos avisos informativos
preexistentes en `sales_history_page.dart`; el aviso de estilo en
`reports_repository.dart` se corrigió y su análisis dirigido quedó limpio.
Estas pruebas PGlite no sustituyen concurrencia en PostgreSQL real.

**Alcance remoto confirmado (19/11/26):** por solicitud explícita se ejecutó
`staff_role_templates_operational_update.sql` en el proyecto de producción
`app_integral_complete`. El preflight encontró una membresía de personal, cero
plantillas y cero filas incompatibles; la migración no cambió filas de
membresías ni plantillas. El postflight confirmó la restricción validada con
acciones de Mesas/Comandas, RLS activo, lectura directa denegada y RPC de
guardado ejecutable por `authenticated` pero no por `anon`. Los conteos de
membresías y plantillas permanecieron iguales. No se crearon cuentas,
plantillas ni datos de prueba remotos.
Ese preflight valida solo este estado: en otra base, permisos legacy de
`billiard_tables` o `dine_in` sin acciones podrían impedir agregar la constraint.
Antes de una nueva ejecución, repetir el diagnóstico inmediatamente antes y
pausar cambios de membresías durante la migración.

**No desplegar ni habilitar todavía los RPC de servicio:** `staff_table_service_partial.sql`,
`staff_table_checkout_partial.sql` y `staff_table_late_adjustment_partial.sql`
siguen siendo preparación local; no ejecutar `staff_rollout_install.sql` en
producción ni asignar todavía los permisos operativos a una cuenta real.
`staff_role_templates.sql` es la instalación base ya aplicada; no repetirla.
Los cambios de `add_staff_account_fields.sql` y los SQL regenerados son para
despliegues coordinados futuros. El árbol de trabajo contiene cambios y
archivos nuevos sin commit de toda esta labor: no revertirlos ni asumir que ya
están publicados.

**Últimas validaciones:** pasaron 17 pruebas Flutter dirigidas, 6 pruebas
TypeScript de identidad, 3 pruebas PostgreSQL/PGlite para plantillas, cuentas y
rollout, análisis Dart dirigido y `git diff --check`. Se comprobó que una acción
sin padre y un padre sin acciones se rechazan, y que Mesero conserva solo
apertura y consumo. El rollout se regeneró desde sus fuentes. El postflight
remoto fue de solo lectura y confirmó los permisos y conteos descritos arriba.
También pasaron las pruebas anteriores de visibilidad/caché y SQLite 57→60.
PGlite no certifica concurrencia real PostgreSQL.
En la continuación de la pantalla dedicada también pasaron
`staff_access_flow_test.dart`, `staff_table_visibility_repository_test.dart`,
`staff_table_service_sync_test.dart`, `staff_table_service_outbox_test.dart`,
`staff_table_late_migration_test.dart`, `staff_table_conflict_repository_test.dart`,
`staff_table_checkout_snapshot_repository_test.dart` y
`staff_table_checkout_outbox_test.dart`; el análisis Dart dirigido de cinco
archivos modificados no reportó problemas.
En esta continuación pasaron de nuevo `staff_access_flow_test.dart` y
`staff_table_conflict_repository_test.dart`; el análisis Dart dirigido de la
página de servicio y la prueba integrada no reportó problemas.
La auditoría local de aperturas rechazadas también pasó
`node --test test/staff_table_service_test.cjs`, incluyendo reinstalación
idempotente de SQL, autorización, repetición de revisión y conservación del
estado de la mesa.
En la integración del ajuste tardío pasaron las pruebas PGlite
`staff_table_checkout_test.cjs` y `staff_table_service_test.cjs`; cubren
instalación repetida del SQL, permisos, actualización concurrente del snapshot,
pago insuficiente, precio/stock inválido, rollback, paquete/promoción,
idempotencia, inventario, conflictos y preservación de la venta original.
Pasaron también las pruebas Flutter del snapshot paginado, recuperación durable
del outbox, migración 57→61, cobro existente y flujo de acceso; `flutter analyze`
dirigido no reportó problemas. Ningún SQL se desplegó ni se habilitó un permiso
real. Aún falta verificar la experiencia de cobro y ajuste en dispositivos.
El outbox ordinario también pasó recuperación tras respuesta
perdida, protección ante conflictos, cobro de servicio de otro actor sin tocar
su borrador local y liberación de una solicitud rechazada con `PST02`; el flujo
de acceso confirma que una cuenta con solo `charge` puede entrar y ver su acción
de cobro, pero no abrir servicios ni revisar conflictos.
La prueba antigua `sale_business_sync_test.dart` conserva el fallo ajeno
descrito más abajo y no se corrigió.

### Siguiente desarrollo acordado: roles y mesero

**Avance local:** el formulario de personal ofrece recomendaciones iniciales
para Mesero, Cajero, Encargado y Administrador. Aplicarlas requiere confirmación,
reemplaza únicamente la selección del formulario y permite ajustes posteriores;
no modifica otras cuentas. Mesero no selecciona Venta rápida; Cajero y Encargado
recomiendan Venta rápida como única función actualmente disponible. La opción
Administrador no concede privilegios administrativos. Se muestran las acciones
previstas de mesas, comandas y cuentas como pendientes, sin habilitarlas. La
cuenta de mesero solo puede guardarse si se selecciona al menos un módulo hoy
disponible: todavía no se puede crear una cuenta operativa solo de mesero.

**Plantillas personalizadas implementadas localmente:** desde el formulario
pueden cargarse, crearse, actualizarse, eliminarse y aplicarse por copia.
Persisten por negocio y solo las gestiona un administrador activo que no deba
cambiar contraseña. Las revisiones rechazan cambios obsoletos; se vuelve a
consultar antes de aplicar una plantilla. Editarlas o borrarlas no cambia
cuentas existentes. Admiten solo los permisos del piloto ya habilitados, o
ninguno; las recomendaciones iniciales siguen siendo fijas en código.

El incremental `supabase/staff_role_templates.sql` **ya está aplicado** al
proyecto remoto; se comprobaron RLS, falta de acceso directo autenticado,
funciones con permisos previstos y cero plantillas guardadas. Se actualizó el
código en ambos teléfonos con hot reload, sin errores de ejecución reportados.
No se ha creado ninguna plantilla real ni verificado su uso completo en la UI.
El conector de base de datos de VS Code no encontró conexión activa, pero la
CLI Supabase autenticada sí funcionó. No ejecutar la instalación inicial.
Pruebas locales: 14 Flutter y una prueba PGlite de aislamiento, autorización,
revisiones y ausencia de cambios en membresías; análisis dirigido sin errores.

**Mesero, base local:** SQLite sube a versión 58 y agrega una
cola de borradores para aperturas de mesas/comandas y consumos, separados por
cuenta y negocio. Conserva los registros al reabrir, rechaza identificadores
reutilizados con datos distintos y revierte si cambia el ámbito durante la
escritura. Se agregó sincronización preparada con confirmaciones validadas e
idempotentes: ante respuestas perdidas, inválidas o cambios de sesión, se
conserva lo pendiente; los consumos previos de una apertura en conflicto
también se envían y conservan para revisión. La migración 55→56 añade la marca
de confirmación sin borrar consumos existentes.

**Servidor preparado localmente:** `supabase/staff_table_service_partial.sql`
bloquea la fila de mesa al arbitrar, acepta la primera apertura confirmada y
conserva la otra como conflicto; guarda consumos por UUID sin cobrar ni
descontar existencias. Incluye autorización granular provisional y consulta
paginada de conflictos y sus consumos para quien tenga permiso de ver todos.
La implementación y el repositorio de consulta se probaron con fixtures
aisladas, incluidas revocación, cuenta/negocio ajenos, reintentos, rollback y
paginación. PGlite no sustituye una prueba de concurrencia real de PostgreSQL.

**Protección administrativa parcial, también local:** el SQL preparado agrega
un índice de servicio activo por mesa y un trigger que rechaza cambios o
eliminaciones legacy sobre una mesa con servicio de personal activo, con código
`PST01`. La sincronización guarda en SQLite una copia del envío rechazado,
mantiene la mesa pendiente y, una vez identificado el conflicto, no reintenta
la mesa ni aplica una eliminación remota sobre ella. La pantalla advierte del
conflicto y el registro de venta impide cobrar la mesa identificada. La
migración 56→57 crea este registro sin eliminar datos previos.

Si una descarga encuentra una eliminación remota frente a una mesa
con cambios locales pendientes, ahora conserva la mesa y registra fotografías
de los datos locales y remotos para revisión, en lugar de borrar el consumo.
También protege cambios que aparecen entre las dos descargas del mismo ciclo;
una mesa ya sincronizada sigue aceptando la eliminación remota. El registro
`table_sync_conflicts.payload` conserva los envíos rechazados como antes; para
estas eliminaciones usa un objeto con `kind: remote_deleted`, `local` y
`remote`. No hay una migración nueva de SQLite para este avance.

**Eliminación local protegida:** Ajustes ya no elimina una mesa o comanda si
tiene servicio activo, tiempo iniciado, consumos pendientes o un conflicto
local; también se bloquea si no se pueden interpretar los consumos. Muestra
el motivo al usuario. La eliminación de varias mesas comprueba todas antes de
modificar cualquiera, y las mesas libres siguen eliminándose normalmente.
Se validó aislamiento por negocio y cambio de cuenta durante la operación.

Esta protección **no es una solución completa de cobro ni de conflictos**:
todavía no hay pantalla para consultar o resolver las copias guardadas, y un
dispositivo desconectado no puede saber de inmediato que existe un servicio de
personal. Un cobro anterior a detectar el conflicto y los envíos que ya están
en curso aún requieren protección integral en servidor. La liberación de mesa
tras el cobro sigue pudiendo limpiar consumos antes del rechazo remoto; no
confundir la protección de eliminación desde Ajustes con un cobro seguro.
El registro de venta, la baja de inventario y
la liberación de mesa siguen siendo pasos separados; hay que integrar un cobro
transaccional e idempotente antes de activar la función. El trigger se probó en
PGlite, no con transacciones concurrentes PostgreSQL reales.

**Decisión de cobro acordada:** al activar el servicio de meseros en un negocio,
las aperturas y consumos podrán seguir offline, pero el cobro de mesas y
comandas se confirmará únicamente con conexión y respuesta del servidor. Sin
confirmación no se debe presentar la operación como cobrada ni emitir ticket de
venta; conservar la cuenta para recuperación. Venta rápida no forma parte de
esta decisión.

**Preparación de consulta previa de cobro:** el SQL local incorpora
`staff_table_checkout_snapshot`, con permisos provisionales separados de cobro
para billar y comandas, que comprueba servicio activo y coherencia de la mesa.
Devuelve consumos paginados, revisión, hora del servidor, costo de tiempo y
total; si se agrega un consumo entre páginas, rechaza la revisión anterior.
El repositorio Dart exige que todas las páginas coincidan en cuenta, servicio,
mesa, revisión y cantidad de consumos, y verifica el total con los detalles.
Usa el importe más reciente cuando cambia el tiempo durante la paginación.
Esta consulta es solo lectura: no cobra, valida precios ni existencias, ni
cierra la mesa. Ni el SQL ni el repositorio están desplegados o conectados a la
UI; PGlite no comprueba concurrencia real entre transacciones PostgreSQL.

**Consumos tardíos preparados:** si un servicio ya está cerrado, el servidor
guarda los consumos recibidos posteriormente como conflictos, sin agregarlos a
la venta ni descontar inventario. Los reintentos de consumos que sí habían
llegado antes del cierre conservan su estado original. La consulta de conflictos
distingue una apertura disputada de un consumo tardío y, en este último caso,
solo muestra los consumos tardíos. El sincronizador conserva esta distinción en
SQLite; la migración 57→58 mantiene los consumos existentes. También maneja una
confirmación de apertura perdida si el servicio ya fue cerrado.

Esta parte se probó localmente con PGlite y Flutter, incluyendo respuestas
perdidas, reintentos y reapertura de la base. Aún no existen la pantalla de
revisión ni la resolución de los conflictos. No se han desplegado estos cambios.

**Cobro transaccional preparado localmente:** el nuevo incremental
`supabase/staff_table_checkout_partial.sql` comprueba permisos, revisión,
consumos, precios, tiempo, existencias y pago; registra venta, detalles y
movimientos, actualiza inventario y cierra el servicio y la mesa en una sola
transacción. El UUID permite recuperar el mismo resultado sin duplicar la venta;
si cambian los datos, se revoca el permiso o la venta fue anulada, rechaza el
reintento. Los paquetes y componentes de promociones descuentan sus productos
base. Un consumo recibido después del cierre queda como conflicto.

**Cobro completo obligatorio:** por indicación del usuario, mesas y comandas no
se pueden cerrar con un importe recibido inferior al total. La pantalla actual,
el repositorio local y el cobro transaccional preparado rechazan el importe
insuficiente; no se registra la venta ni se libera la mesa. Para tarjeta y
transferencia la pantalla registra como recibido el total final. No cambia Venta
rápida ni las cuentas de clientes/jugadores.

El costo de tiempo se recalcula en el servidor al confirmar; si ya no coincide
con el mostrado, devuelve `PST03` y no cobra. La consulta previa ya proporciona
ese importe del servidor, aunque aún no está conectada a la pantalla. El incremental no concede
ejecución a cuentas autenticadas y no está conectado a la aplicación. La prueba
PGlite cubre reintentos, rechazo, rollback de inventario y fallo al cerrar, pero
no prueba concurrencia real. Para activarlo también se requiere proteger todas
las escrituras de promociones mediante su RPC y las demás rutas legacy.

**Siguiente paso:** preparar una solicitud local durable para recuperar respuestas
inciertas, incluida la reconciliación de inventario. Integrar los conflictos
tardíos con su revisión y resolución, y conectar el cobro con las pantallas y la
sincronización administrativa antes de habilitar los permisos.

**No desplegar ese SQL ni habilitar al mesero todavía.** Falta integrar y
proteger ambos caminos administrativos, completar permisos reales, visibilidad,
traspaso, resolución de conflictos, inventario, cobro y pantallas.
Los precios y productos recibidos son fotografías para revisión, no una venta
ni una validación de inventario. La cola y su sincronizador aún no están
conectados a ninguna pantalla o ejecutor automático. Pasaron 31 pruebas Flutter
dirigidas y la prueba SQL PGlite; análisis dirigido sin
errores. La protección de eliminaciones remotas se verificó con cuatro pruebas
Flutter dirigidas y análisis sin errores. La protección de eliminación local se
verificó con cinco pruebas dirigidas y análisis sin errores. La prueba previa
`test/sale_business_sync_test.dart` falla antes de
su sección de mesas: espera que un resumen no cambie al agregar una compra a
crédito, pero ahora el campo `creditPurchases` sí aumenta a 250. No se modificó
esa prueba ni la lógica de informes, ajenas a este cambio. La migración local se
aplicará al siguiente inicio de la app; no se reiniciaron los teléfonos por este
cambio de preparación.

Aún faltan los permisos operativos de ventas, autorización, asignación y
sincronización offline. No cambiar los permisos reales de mesero1 ni desplegar
funciones incompletas. La cuenta conserva sus permisos actuales hasta una
autorización específica para modificarlos.

- Los roles son **plantillas de configuración rápida editables**, no límites
  rígidos: proponer Mesero, Cajero, Encargado y Administrador, y permitir que
  se creen otros puestos con funciones seleccionables. El administrador puede
  aumentar o reducir permisos en cada cuenta. Cambiar una plantilla afecta
  futuras aplicaciones del rol, no modifica usuarios existentes.
- **Mesero recomendado:** iniciar tiempo en mesas de billar y anotar consumos
  en mesas, comandas y cuentas de clientes/jugadores, sin cobrar ni cerrar la
  venta por defecto. Venta rápida no forma parte de esa recomendación porque
  implica cobro inmediato. Se pueden conceder excepciones expresamente.
- Cada mesero ve los servicios libres y los asignados a él; no debe ver ni
  modificar los ocupados por otro mesero. Cajero y encargado ven todos por
  defecto y pueden cobrar los servicios autorizados. Estas diferencias deben
  depender de permisos efectivos, no solo del nombre escrito del puesto.
  Encargado o administrador pueden traspasar un servicio a otro mesero.
- Separar permisos de iniciar/abrir, anotar consumo, cobrar/cerrar, ver todos
  y traspasar, por tipo de servicio según corresponda. Todas las opciones
  deben aparecer en el catálogo, pero no se deben asignar como funciones
  operativas hasta que sus controles reales estén implementados y probados.
  Conservar el acceso real de administrador como una autorización protegida;
  nombrar una plantilla «Administrador» no debe otorgarlo por sí solo.
- **Sin conexión:** se permite trabajar offline. Si dos dispositivos abren
  el mismo servicio, gana la primera apertura confirmada por el servidor; la
  otra y sus consumos se conservan para revisión del encargado, sin borrarlos
  ni cobrarlos automáticamente. Mientras esté desconectado, un dispositivo
  puede mostrar como libre una mesa que otro ya ocupó: no prometer visibilidad
  instantánea ni exclusividad absoluta offline.
- La asignación, visibilidad, autorización por acción, traspaso, sincronización
  idempotente y resolución de conflictos requieren control de servidor además
  de interfaz. Reutilizar la apariencia y componentes administrativos de
  billar, comandas y cuentas donde sea seguro; no reutilizar sin proteger sus
  repositorios o botones de cobro. La sincronización actual de mesas escribe
  localmente y sube en segundo plano, sin titular de servicio ni arbitraje:
  no habilitarla directamente para personal como si ya cumpliera estas reglas.
- Validar con fixtures aisladas, dos meseros, cajero/encargado, negocios
  distintos, revocación, cobro no autorizado, traspaso y dos aperturas offline.
  No inventar operaciones en producción. Mantener el comportamiento actual del
  administrador y no subir cambios a Git automáticamente.

### Corte vigente: pasos 1, 2 y 3 implementados

- **No detener el desarrollo por falta de datos ni crear operaciones ficticias.**
  La ausencia de compras reales ya fue confirmada; se validan cálculos y bordes
  con fixtures aisladas. Los datos reales/impresora se comprobarán cuando existan.
- **Informes por subcategoría:** Ventas (`reports_sales`), Compras
  (`reports_purchases`), Flujo de caja (`reports_cash_flow`), Kardex
  (`reports_kardex`) y Utilidad (`reports_profit`). La casilla del módulo marca
  los cinco hijos; no guarda el permiso amplio legacy `reports`.
  Un hijo no habilita los otros ni sus operaciones de negocio.
  La ruta admite cualquiera de los permisos hijos y muestra solamente los
  asignados. `StaffReportsPage` sustituye la página exclusiva de Compras y
  reutiliza su carga, fechas, errores, sesión y paginación.
  No montar `ReportsPage` administrativa en el portal ni copiar cinco pantallas.
- **Servidor de informes:** nueva RPC `staff_read_report` para las cuatro
  subcategorías adicionales; Compras conserva su RPC ya probada.
  Solo consulta, membresía vigente, billar/campos/rango acotados, sin SELECT
  directo adicional. Ventas/Kardex: páginas de 50; totales completos.
  **Dato de esquema confirmado:** `date` de ventas/compras remoto es TEXT;
  `sale_details.cost_available` no existe remotamente, es una marca local.
  Usar `cost_at_sale` nullable para disponibilidad remota, no inventar columna.
  Si faltan costos o existen salidas legacy sin clasificar, Utilidad no presenta
  una ganancia inventada. Aportes/retiros/parciales nuevos no son gastos.
- **Modelo de Caja elegido expresamente:** una sola caja compartida por negocio,
  con apertura/cierre en línea. `SharedCashRepository` reutiliza
  `CashOperationsPage`, sus formularios, conceptos y comprobantes.
  Backend en `shared_cash.sql`: tablas separadas de turnos, movimientos y
  solicitudes; RLS y sin acceso directo autenticado/anónimo.
  Índice único de turno abierto, bloqueo por negocio, UUID idempotente y actor
  real de Auth. Apertura, aporte, gasto/retiro, parcial y cierre se confirman
  remotamente. Cierre/reapertura explícita es una sola transacción.
- **Entradas manuales y contabilidad:** aporte aumenta efectivo, no venta ni
  utilidad; gasto, retiro de capital y parcial tienen clasificación diferente.
  No se duplican movimientos compartidos en `cash_outflows`.
  Informes administrativos incorpora una caché separada; un cierre legacy
  excluye esa caché. Sin conexión se advierte que puede faltar información
  compartida y no se emite utilidad como actualizada.
  SQLite sube a **54** con caché y solicitudes pendientes; no borra datos.
- **Respuesta perdida:** se conserva la solicitud por actor/billar en SQLite;
  se reintenta con el mismo UUID. Resolver/cancelar nunca revierte una ya
  aplicada y sella las canceladas para que no se ejecuten después.
- **Límite financiero explícito:** bloquear apertura/cierre si este dispositivo
  tiene operaciones pendientes. Antes del corte, confirmar también sincronización
  de los demás teléfonos. El servidor no conoce sus ventas todavía desconectadas.
  Se conserva la fotografía original del cierre; el histórico marca conciliación
  si después cambian sus operaciones. No prometer balance físico definitivo ni
  modificar diferencias cerradas para esconder operaciones tardías.
- **Histórico compartido:** turnos y movimientos paginados; reimpresión de
  cierres históricos y movimientos del día sin volver a registrarlos.
  Los turnos locales antiguos siguen separados. Si hay uno abierto, cerrar
  explícitamente ese turno antes de usar la nueva Caja; no migrarlo/importarlo
  automáticamente ni reabrir otro legacy desde ese cierre.
- **Despliegue confirmado:** `staff_reports_update.sql` aplicado incrementalmente
  y diagnóstico de metadatos correcto; no se reaplicó instalación inicial.
  `player-admin` **ACTIVE, versión 9, verify_jwt=true**. No se modificaron
  membresías, permisos reales, contraseñas ni secretos.
  Nuevas RPC públicas sin ejecución anónima; cálculo interno de Caja sin
  ejecución autenticada; tres tablas nuevas protegidas e índice único presente.
- **Validación final:** **19 pruebas Flutter + 10 Node/PostgreSQL aprobadas**;
  análisis de los archivos afectados y Deno check limpios.
  Incluye actualización repetible con personal existente sin alterar filas,
  aislamiento/revocación, totales/páginas, clasificación, respuestas perdidas,
  persistencia de UUID, cancelación, cambio de turno y conciliación tardía.
  Se corrigió el generador para insertar SQL mediante callback de `replace`:
  no usar reemplazo string con `$$`, porque JavaScript lo reduce a `$`.
- **Ambos teléfonos actualizados por hot restart, conservando datos y sesiones.**
  A60 abrió Caja administrativa y realizó lectura autenticada real con
  `loading=false; error=null; repo=SharedCashRepository; pending=false`.
  M2004 conservó branding, usuario y las cuatro cards autorizadas; Informes
  abrió la página compartida con `loading=false; error=null; loaded=true`,
  cero compras y **un solo informe autorizado**.
  No se abrieron/cerraron turnos ni registraron aportes, ventas, compras o retiros.
  Ambos sin errores Flutter tras reiniciar. No equivale a reinstalar APK.

### Siguiente punto, sin repetir lo anterior

1. Revisar la distribución de permisos/roles y la equivalencia visual de las
   pantallas de personal con administración, como pidió el usuario. Reutilizar
   componentes de consulta, pero no habilitar acciones administrativas.
   No se rediseñaron todas las pantallas ni se prometió que ya sean idénticas.
2. Los cuatro informes nuevos están implementados, **no asignados a mesero1**.
   Conserva Venta rápida, Inventario, Compras e Informes/Compras. Cualquier
   cambio de permisos reales necesita autorización específica nueva.
3. **Caja sigue bloqueada para personal**, tanto en Edge como en rutas.
   Falta definir/integrar su permiso operativo por rol antes de habilitarla,
   probar entrega física/impresora cuando sea posible y modelar pagos/abonos
   de cuentas por pagar sin duplicar la compra.
4. Cambios acumulados siguen locales, sin commit/push posterior a
   `407c215df409396dac91703bb73f8868b3aef054`. No publicar automáticamente.

### Historial confirmado anterior a esta ampliación: no repetir

Los bloqueos de Informes completo y los turnos exclusivamente locales descritos
debajo corresponden al corte anterior. El estado vigente es el de arriba.

- El piloto de personal **ya está habilitado**, tanto en Supabase/Edge como
  en los perfiles de VS Code. No falta activar roles para iniciar sus pruebas
  limitadas: Venta rápida, Inventario de consulta, Compras/proveedores e
  Informes de compras independiente.
- **Contraseña temporal simplificada y desplegada:** las altas nuevas usan
  14 caracteres, sin `0/O` ni `1/I/l`, y mantienen el cambio obligatorio.
  Auth registra `staff_credential_version: 2`; recuperar una cuenta anterior
  sin ese campo devuelve su contraseña original de 47 caracteres.
  No se modificaron cuentas existentes, el HMAC ni su fingerprint.
  No hace falta SQL, recompilar la app ni repetir este despliegue.
- **Catálogo completo por etapas, elegido por el usuario:** Agregar/Editar
  usuario ya muestra diez módulos y sus subcategorías desplegables, incluyendo
  Caja y turnos como módulo independiente pendiente de autorización para personal.
  Los tres módulos operativos integrados y la subcategoría Informes/Compras
  tienen casillas habilitadas. Los demás indican pendiente de integración;
  Informes completo y Caja para personal permanecen bloqueados.
- **Primer permiso granular real terminado: Informes/Compras.**
  `reports_purchases` se guarda en `allowed_modules` de manera independiente.
  Permite ver la card Informes y un informe dedicado de compras no anuladas,
  con fechas, totales completos del rango, pagado/saldo registrados y páginas
  de 50 registros. No monta los informes administrativos, no permite anular,
  ni concede Compras operativas, proveedores completos u otros informes.
  La RPC verifica la membresía vigente y el billar; el cliente vuelve a validar
  permiso/sesión después de la lectura y descarta respuestas obsoletas.
  **Servidor actualizado:** `staff_purchase_reports_update.sql` aplicado,
  diagnóstico de metadatos correcto y `player-admin` **ACTIVE, versión 8**,
  JWT habilitado. El despliegue no reaplicó la instalación inicial ni modificó
  cuentas, solicitudes, secretos o políticas de lectura directa.
  Validación: **10 pruebas Flutter + 8 Node/PostgreSQL aprobadas**, análisis de
  8 archivos Dart y Deno check limpios. Incluye actualización SQL repetible con
  personal existente, crédito, paginación, acceso entre billars y revocación.
  **Cliente ya cargado en ambos teléfonos desde VS Code:** A60L y M2004J19C
  conectados al DTD del proyecto, conservando datos y sesiones. El A60 abrió el
  inicio administrativo y Configuración/Personal; el M2004J19C conservó el inicio
  original de personal con logo, nombre del negocio y usuario de la membresía.
  **Con autorización explícita del usuario**, se añadió únicamente
  `reports_purchases` a mesero1 desde el formulario administrativo, conservando
  `quick_sale`, `inventory` y `purchases`. Se comprobó Informes completo bloqueado
  y la casilla independiente de Compras seleccionable.
  Tras actualizar permisos en el M2004J19C aparecieron las cuatro cards esperadas;
  Informes abrió `StaffPurchaseReportPage` y la lectura autenticada real terminó
  con `loading=false`, sin error y con respuesta validada. El rango inicial
  no tiene compras: se muestra el estado vacío, no una falla ni datos ficticios.
  No aparecen anulación ni operaciones de caja en esta página.
  Ambos teléfonos sin errores Flutter registrados al cerrar la comprobación.
  No se crearon operaciones reales/ficticias ni se probaron revocación o
  paginación con datos reales; esos casos siguen cubiertos por pruebas locales.
- **Caja separada de Informes en código:** nueva card/ruta administrativa
  Caja y turnos para retiros/gastos, conceptos, apertura y cortes.
  Informes/Caja solo consulta flujo total y movimiento de efectivo.
  Se conserva el fondo inicial, se usa la ventana exacta del turno y se separan
  tarjeta/transferencia del cajón; crédito no se cuenta como pago.
  Abrir otro turno ya no cierra el anterior silenciosamente; cierre y reapertura
  opcional con fondo explícito son una transacción local. Los parciales descuentan
  una vez y los movimientos de hoy permiten reimprimir sin repetir el registro.
  Validación: 11 pruebas Flutter y 4 TypeScript aprobadas, análisis de 10 archivos
  sin incidencias. No se realizaron operaciones reales ni cambios SQL/remotos.
  **Cliente aplicado en ambos teléfonos en el corte posterior:** card
  administrativa presente y Caja ausente del portal de personal. Las operaciones
  y la impresión física siguen pendientes de prueba autorizada.
- **Ya existe una cuenta real de personal y entra al portal.** No volver al
  paso de crear la primera cuenta. Se verificaron su membresía activa y sus
  tres módulos operativos y, posteriormente, el permiso de consulta de Informes
  de compras autorizado por el usuario; no se registraron operaciones ficticias.
- La base y las RPC del piloto están instaladas; `player-admin` está
  desplegado y `STAFF_PILOT_ENABLED=true` está configurado en el servidor.
  El HMAC existente se conservó. No buscarlo, imprimirlo ni rotarlo.
- Los buckets `player_avatars`, `product_images` y `promo_images` **ya son
  privados**. El propietario confirmó logo online/offline en M2004J19C;
  la lectura pública sin autorización fue rechazada. La prueba entre billars
  sigue pendiente, no la privatización.
- **Logo en A60L confirmado por el usuario a las 22:02:** la imagen ya cargó.
  Se cierra el pendiente de imagen ausente. No se confirmó la causa de la demora
  ni se midió el rendimiento; no atribuirlo a un bug o al equipo sin evidencia.
  Investigar solo si vuelve a fallar o la demora se reproduce.
- Compras/proveedores ya están conectados al portal, con solicitudes
  recuperables/idempotentes, tratamiento de rechazos y condiciones de pago
  al confirmar. Se precargan las preferencias del proveedor y se permite una
  excepción para esa compra. Crédito es total en esta etapa; abonos y anticipos
  quedan para cuentas por pagar. Los campos financieros remotos están instalados.
- Configuración ya separa las listas de mesas de juego y comanda. No rehacer
  esa separación ni migrar sus tipos o IDs.
- El inicio de personal ya usa el encabezado y las cards originales:
  nombre, logo privado, color del negocio y usuario de la membresía visible.
  Solo muestra módulos asignados e integrados. Comparte `home_modules.dart`,
  `HomeHeader`, `HomeLayout` y `ModuleCard`, no los sincronizadores del dueño.
- `staff_business_profile.sql` **ya se aplicó remotamente con autorización**.
  Su RPC devuelve solo identidad visual del billar de la membresía activa;
  se verificó ejecución autenticada y ausencia de ejecución anónima.
  No abre SELECT/escritura sobre `billar_settings`.
- El último cambio del inicio se aplicó al M2004J19C mediante **hot restart**:
  guard sin error, identidad cargada, tres módulos correctos y logo privado
  descargado con **3 061 938 bytes**. Esto no equivale a una nueva instalación
  del APK: si se necesita abrir fuera de VS Code, compilar/actualizar la versión
  final conservando datos. No desinstalar ni borrar almacenamiento.
- Validación dirigida del inicio: **6 pruebas Flutter y 3 PostgreSQL/PGlite
  aprobadas**, más análisis de los 8 archivos Dart implicados sin incidencias.
  Incluye cards filtradas, usuario visible, rechazo de identidad de otro billar,
  actualización/revocación de permisos, logo del dueño e imágenes privadas.
  No es una certificación de toda la app ni de producción.

### Continuar aquí: pendientes en orden

1. **Continuar con datos existentes, no repetir la carga ni la asignación:**
   el cliente de ambos teléfonos, la casilla independiente, la card Informes y
   la consulta autenticada real ya están comprobados. Falta revisar un rango que
   contenga compras reales y, si hay suficientes, la siguiente página.
   No crear compras ficticias para llenar el informe. La revocación en vivo o
   retirar módulos operativos requiere autorización específica; no está incluida
   en la aprobación de añadir el informe conservando los permisos existentes.
   El aislamiento con solo `reports_purchases` y la revocación durante lectura
   están probados automáticamente, no con cambios adicionales a la cuenta real.
2. **Ampliar autorización granular por etapas:** continuar con otra subcategoría
   solo después del primer paso. Conservar `reports_purchases`, los tres permisos
   operativos y solicitudes pendientes; no enviar los textos descriptivos restantes
   como permisos ni habilitar casillas sin autorización efectiva del servidor.
   **Caja y turnos ya está separada en código y en el catálogo**, pero su casilla
   de personal permanece bloqueada. Implementar su permiso operativo independiente
   solo con autorización real del servidor, sin volver a meter movimientos en
   Informes. Falta sincronización/identidad de turnos entre dispositivos antes
   de ofrecer una caja compartida a personal; los turnos actuales son locales.
3. **Pruebas reales autorizadas del piloto:** usar la cuenta existente.
   Validar venta, compra/proveedor, inventario de consulta, revocación y
   cambio de contraseña con acciones expresamente autorizadas. El acceso
   actual ya funciona; el primer cambio obligatorio con una cuenta real no
   se declara probado de extremo a extremo solo por las pruebas automatizadas.
   El aislamiento entre billars requiere otra cuenta autorizada disponible.
4. **Cola funcional restante, sin bloquear la corrección del piloto:**
   - Jugador: detalle propio de estadísticas como el administrador y
     retas/training con formas de victoria; training no suma estadísticas
     competitivas y retas sí. No reclasificar historial por suposición.
   - Caja y turnos: aplicar/revisar esta versión en dispositivos e impresora.
     Faltan entradas manuales de efectivo, pagos/abonos relacionados con compras
     sin duplicar el pago original, histórico completo de comprobantes,
     sincronización de turnos y permiso operativo para personal.
   - Cuentas por pagar, abonos/anticipos y demás módulos fuera del piloto.

### Entorno y límites que deben conservarse

- Proyecto remoto vigente: `lxsikbxeuktwufhmsucs`. La CLI **ya está autenticada
  y funciona**; no volver a pedir project ref ni login por una limitación antigua.
  Esta CLI usa `--remote=<ref>` y las consultas SQL en Windows usan `--file`.
- **No reaplicar `staff_rollout_install.sql` sobre este proyecto**: es para
  preparación sin personal, exige cero cuentas y cierra endpoints.
  Las actualizaciones futuras deben ser incrementales y probadas.
- En VS Code, **Ambos telefonos (piloto)** inicia M2004J19C y A60L con sus
  destinos explícitos y `--dart-define=STAFF_PILOT_ENABLED=true`.
  Cada teléfono tiene sesión/consola propia; detener una detiene ambas.
  Los nombres Personal/Administrador del perfil no inician ni cambian cuentas.
- Para flags de compilación, detener y arrancar con el perfil correcto;
  hot reload/restart no cambia los argumentos del arranque existente.
  Las URIs de DTD/VM son temporales: descubrir solo las conexiones actuales
  si se necesita depurar, sin repetir la preparación del backend.
- No borrar datos, crear cuentas/movimientos ficticios, reabrir buckets ni
  ampliar permisos por atajos. Las autorizaciones de limpieza del historial
  no son una autorización vigente para repetir borrados.
- El corte anterior está publicado en Git (`407c215`); los cambios posteriores
  de contraseña, catálogo, Caja, Informes/Compras y documentación siguen locales,
  sin nuevo commit/push. Esto no revierte los despliegues de servidor confirmados.
  Credenciales, `node_modules` y trazas generadas quedan fuera del versionado;
  los logs locales se conservan.

### Archivos y comandos del último corte: Informes/Compras

- Cliente: `staff_purchase_report_repository.dart`, `staff_purchase_report_page.dart`,
  modelo/catálogo/formulario y `staff_route_gate.dart`. Se reutilizan el guard de
  módulos, la sesión aislada y la card original de Informes.
- SQL canónico: `supabase/staff_purchase_report.sql`; actualización generada:
  `supabase/staff_purchase_reports_update.sql`. El generador extrae las funciones
  canónicas de reserva/edición y los campos de membresía; no mantiene copias manuales.
- Verificación remota de solo metadatos:
  `supabase/staff_purchase_reports_diagnostic.sql`.
  Resultado confirmado: RPC instalada, ejecución autenticada sí/anónima no,
  `security definer` sí, constraint ampliada, sin permiso nuevo en políticas
  directas de compras/proveedores, creación/edición de cuentas solo al servicio.
- Validación dirigida:
  `flutter test --no-pub test\staff_purchase_report_repository_test.dart test\staff_account_form_test.dart test\staff_access_flow_test.dart test\staff_management_section_test.dart`
  y
  `node --experimental-strip-types --test test\staff_purchase_report_test.cjs test\staff_rollout_install_test.cjs test\staff_rollout_diagnostic_test.cjs test\staff_identity_test.ts`.
- No se crearon cuentas/compras ficticias remotas, no se asignaron permisos a
  usuarios reales durante el despliegue. En la comprobación posterior se añadió
  únicamente el permiso de informe a la cuenta existente, con aprobación
  explícita; no se realizaron operaciones de caja. El informe requiere
  conexión; no almacena compras en una base local ni ejecuta sincronizadores del dueño.
- La carga dual se inició con el compound existente. El A60L quedó conectado
  primero; la sesión del M2004J19C se inició de nuevo con su perfil individual
  y finalmente quedaron ambas activas. No se diagnosticó la causa de la primera
  desconexión y no se modificaron los perfiles por suposición.
- Para continuar inspección, descubrir las URIs actuales; no reutilizar las
  antiguas. Si Android informa `AppLifecycleState.paused`, pedir que la app
  vuelva al primer plano antes de validar cambios visuales. No cerrar sesión,
  borrar almacenamiento ni simular un estado de ciclo de vida.

## Estado

El aislamiento local y el piloto limitado de personal están integrados y
desplegados, con acceso real de administrador y personal confirmado. La
cuenta de personal ya existe y su inicio muestra identidad del negocio,
usuario y cards autorizadas. **La app completa no está certificada para
producción**: faltan las pruebas reales de operaciones/aislamiento y los
pendientes indicados en el punto de reanudación. Los demás módulos y la
auditoría general siguen pendientes. No distribuir compilaciones de diagnóstico.

Lo que sigue es historial cronológico; ante una diferencia, prevalece el
**PUNTO DE REANUDACION** de arriba y después la entrada más reciente del tema.

El usuario confirmó que los datos locales anteriores pertenecen a una única
cuenta administradora y un único billar. Autorizó exigir cierre y reapertura de
la aplicación para cambiar de cuenta y abrir cada dispositivo con Internet y la
cuenta original para realizar la vinculación.

El usuario indicó después que ya no necesita las operaciones antiguas y que
planea limpiar los datos de Supabase y los locales de los dispositivos de
prueba para comenzar desde cero. A la pregunta sobre qué dispositivos usaría
posteriormente identificó esta PC y el teléfono M2004J19C; mencionó otro
teléfono antiguo que considera limpio. Borrar solo datos remotos no garantiza
un inicio limpio:
los dispositivos con datos locales o pendientes podrían volver a sincronizarlos.
Antes de cualquier borrado hay que identificar y confirmar los destinos y
coordinar el reinicio sin afectar información ajena.

El usuario indicó que no hay respaldo restaurable y eligió continuar sin él,
aceptando el riesgo. Mantener cerradas las aplicaciones anteriores y no
reinstalar ni abrir la del tercer teléfono durante la preparación.
La inspección de solo lectura de la base Windows anterior encontró cero
productos, ventas y compras marcados como no sincronizados, y cero borrados de
productos pendientes; las tablas de las colas nuevas no existen en esa versión.
Esto no demuestra ausencia de otros pendientes. En M2004J19C se identificaron
la base anterior y un archivo journal; no se inspeccionó su contenido. El
usuario confirmó que el A60L detectado es el teléfono antiguo.

El usuario eligió preparar la limpieza de datos operativos del billar en
Supabase conservando cuenta, membresías y configuración, y limpiar los datos
locales de esta PC y M2004J19C. Storage no está incluido automáticamente en
esta elección.
Posteriormente eligió conservar las cuentas Auth de los tres jugadores aunque
se borren sus fichas y preparar una limpieza de imágenes. Luego indicó que
puede cargar un logo nuevo y eligió incluir el logo actual en la limpieza.
La consulta de Storage reportó 18 objetos en `product_images`, 12 en
`player_avatars` y un logo configurado que coincide por sufijo con un objeto;
esa coincidencia no verificaba su origen. Se acordó revisar las rutas
compartidas y autorizar el borrado concreto mediante Storage, no SQL. No se
han borrado las cuentas Auth de los jugadores.
El usuario indicó que revisó las 30 rutas y que todas pueden incluirse en el
plan, incluido el logo, y autorizó el borrado concreto de 18 objetos de
`product_images` y 12 de `player_avatars` mediante Storage. La lista compartida
contenía 27 imágenes y tres objetos `.emptyFolderPlaceholder`. Después de la
limpieza, la consulta del usuario solo reportó cuatro marcadores de carpeta
en esos dos buckets, incluido uno nuevo en la carpeta de avatares: no son
imágenes. Posteriormente se cargó un logo nuevo.
El usuario autorizó abrir la compilación Windows nueva: se abrió y mostró el
inicio de sesión. El usuario inició sesión y la app mostró el panel de
administrador y los datos del negocio. El usuario informó que seleccionó y
guardó un logo; la imagen aparece en el panel de Windows. La consulta del
usuario confirmó una configuración cuya referencia coincide con un objeto en
la ruta de logos del billar. Esa coincidencia no verifica por sí sola el origen
de la URL. Los buckets siguen públicos.
El usuario abrió la app nueva en M2004J19C e inició sesión; el negocio coincide,
pero el logo no aparecía. Se identificó que el inicio de sesión inicial no
guardaba la URL remota, aunque el arranque posterior sí lo hace. Una prueba
reprodujo el fallo y pasó tras corregirlo; también pasaron las pruebas dirigidas
de sesión y el análisis de los archivos afectados. El APK debug corregido se
compiló y, con autorización, se actualizó en M2004J19C sin borrar datos; el
hash del APK instalado coincide con la compilación. Tras reabrirla, el usuario
confirmó que el logo se muestra en el teléfono. Un primer intento de cerrar
sesión quedó en espera: el registro mostró el evento local de cierre, sin
confirmar el resultado remoto. Tras cerrar y abrir la app, el usuario informó
que cerró sesión y volvió a entrar correctamente y el logo cargó. También
reportó una excepción del guard de preferencias durante el cierre, sin traza;
su causa y el bloqueo inicial siguen sin determinarse. El inicio de sesión
corregido pasó la prueba automatizada; el reingreso real conserva preferencias
y no reproduce un primer inicio con datos locales vacíos.
Al retomar, una prueba aislada reprodujo la misma excepción al reconstruir la
pantalla de sesión mientras el ámbito ya estaba retirado. Se evitó esa lectura
y se limitó a 12 segundos la espera del cierre remoto; si vence, la app informa
que no se confirmó. La prueba también comprobó esa salida, y pasaron cuatro
pruebas dirigidas y el análisis de los archivos afectados. El APK debug nuevo
compiló y, con autorización, se actualizó en M2004J19C conservando datos; el
hash instalado coincide. Falta probarlo en el teléfono. Esto no demuestra que
la excepción original tuviera exactamente la misma traza; tampoco limita el
tiempo de la sincronización previa al cierre.
Durante esa prueba volvió a aparecer la excepción: el usuario compartió el
registro, que identifica `ScopedRemoteImage` después del evento de cierre.
Una prueba reprodujo la recarga indebida de la imagen privada al cerrar
sesión. Se corrigió para no iniciar cargas privadas sin sesión y se verificó
que la imagen vuelva a cargarse al entrar; pasaron las pruebas dirigidas y el
análisis. El APK posterior con esta corrección se instaló en M2004J19C con
autorización, conservando datos; el hash coincide. Al repetir la prueba, la
excepción persistió. La pila facilitada por el usuario identificó una lectura
de `businessName` en el panel principal oculto tras retirar la cuenta. Se
protegió el panel sin relajar el guard de preferencias y se probó la apertura
con el ámbito retirado; pasaron seis pruebas dirigidas y el análisis. Se compiló
otro APK y se instaló con autorización en M2004J19C conservando datos; el hash
coincide. El usuario confirmó que cerró sesión y volvió a entrar correctamente
con esa versión. La prueba automatizada no reproduce la secuencia exacta de
reconstrucción de una ruta ya abierta.
El registro Android mostró nueve mesas descargadas después del inicio; el
diagnóstico de cero registros corresponde al momento anterior a abrir la app
y ya no debe suponerse vigente. El diagnóstico posterior compartido por el
usuario confirma nueve mesas remotas y cero en los demás conteos operativos.
El código de inicio crea localmente las mesas configuradas si no existen y la
sincronización sube las pendientes; esto puede explicar su reaparición, pero
no confirma por sí solo cuándo ni desde qué dispositivo se crearon. No repetir
el borrado operativo. El usuario confirmó que las nueve mesas son correctas
y desea conservarlas.
Después se revisó el estado de personal: la sección de gestión, las acciones
Edge de gestión y el acceso normal continúan deshabilitados. El cliente ya
integra cambio obligatorio de contraseña, portal, venta rápida con caché
separada e inventario online de consulta, únicamente bajo parámetros explícitos
de integración desactivados por defecto. Los demás módulos no se abren para personal. El detalle vigente
y las pruebas más recientes están al final de este documento; las siguientes
notas registran las etapas previas, no el estado final de esta integración.
En la revisión inicial la RPC de venta no estaba conectada. Pasaron ocho pruebas Flutter
dirigidas de formularios, creación y acceso, y seis pruebas SQL aisladas de
creación, permisos y ventas. No validan el despliegue ni habilitan personal.
Se preparó localmente una resolución de personal, activa únicamente en
pruebas por un parámetro de integración deshabilitado por defecto: verifica
membresía activa, billar, rol, usuario, módulos y cambios de sesión; el inicio
y el arranque siguen bloqueando ese tipo de cuenta. No es una integración
operativa: faltan el cambio obligatorio de contraseña, rutas y permisos por
módulo, las operaciones transaccionales y pruebas reales coordinadas. No se
aplicaron cambios remotos ni se habilitó personal.
Pasaron 17 pruebas Flutter dirigidas de acceso, inicio y navegación, y el
análisis de los archivos afectados. Las respuestas de membresía se simularon;
esto no sustituye pruebas con sesiones y políticas reales de Supabase.
Se preparó también una cola local para la venta rápida de personal: conserva
solicitud, identificador y respuesta remota por cuenta y billar, y reutiliza
la solicitud si se pierde la respuesta. La migración SQLite de versión 45 a 46
conserva los datos existentes. Pasaron tres pruebas Flutter dirigidas, el
análisis de los archivos afectados y la prueba SQL aislada de la RPC. El
transporte se probó con respuestas simuladas, no contra Supabase. La cola no está conectada al cobro.
Se preparó la conciliación local transaccional: el borrador de la RPC registra
los productos cuyo stock afectó cada venta y devuelve un comprobante sin
costos; el cliente conserva revisiones más recientes, registra la venta una
sola vez y retira el pendiente en la misma transacción. La migración SQLite 47
conserva solicitudes de la versión 46. El comprobante, el transporte y el
cliente todavía deben probarse conjuntamente con sesiones reales; tampoco se
han integrado a la pantalla de cobro. Se preparó el vínculo de la reserva
local al pendiente: bloquea cambios del carrito mientras se recupera una venta
y la libera en la misma transacción de conciliación, solo si no cambió.
Solicitudes de versiones anteriores sin instantánea no se liberan
automáticamente. Una descarga de stock con revisión anterior ya no reemplaza
una revisión local más reciente.
La migración SQLite 48 distingue costos no disponibles de costos cero. El
comprobante remoto solo incluye el costo histórico para personal autorizado a
informes; si falta algún costo, el informe indica que no está disponible y
deshabilita su ticket. Todavía falta recuperar costos para ventas ya
conciliadas cuando se habilite posteriormente el permiso de informes.
Las reservas siguen siendo locales, no coordinadas entre dispositivos; la
edición concurrente de promociones y la coexistencia con el administrador
offline siguen pendientes. Ambas RPC de personal siguen sin permiso de
ejecución y el SQL no se ha aplicado.
El usuario eligió conservar el modo offline del administrador: el personal
revalidará el stock al cobrar, pero podría vender existencias reservadas por
el administrador mientras este no tiene conexión. No presentar esa
revalidación como una garantía de reservas globales.
Pasaron cuatro pruebas Flutter dirigidas, tres pruebas PostgreSQL aisladas y
el análisis de los archivos afectados. Se cubrieron reversión local ante
conflicto o cambio de sesión, reintento sin duplicados, revisión más reciente
y promociones con varios componentes; no son pruebas de extremo a extremo.
Posteriormente pasaron cinco pruebas Flutter dirigidas y tres SQL aisladas de
reservas, costos y revisiones. El análisis dirigido reportó una advertencia
informativa preexistente de contexto asíncrono en la pantalla de informes.
Se preparó [owner_promo_atomic_partial.sql](supabase/owner_promo_atomic_partial.sql):
precio, datos y componentes de una promoción se guardan en una transacción
idempotente que bloquea la misma fila que la venta y rechaza revisiones
antiguas. Sus políticas impedirían los métodos actuales de escritura directa:
**no aplicar** hasta sustituirlos, integrar la cola offline del administrador
y validar creación, edición, archivado y concurrencia reales. El EXECUTE sigue
revocado. Pasaron cinco pruebas Flutter dirigidas y cuatro SQL aisladas;
PGlite no sustituye pruebas de transacciones concurrentes en Supabase.
Se conectó experimentalmente la cola offline del administrador a la RPC
atómica de promociones, solo mediante `ProductRepository(atomicPromoSync:
true)`; el valor usado por la aplicación sigue desactivado. La versión SQLite
49 agrega la cola y la migración desde la 48 preservó los pendientes en una
prueba aislada. Creación, edición y archivado guardan el marcador en la misma
transacción local; la solicitud conserva actor, billar e identificador para
reintentar una respuesta perdida. Las ediciones posteriores permanecen
pendientes. El sincronizador anterior no sube productos con un marcador
atómico pendiente, y los métodos anteriores de edición y archivado del
repositorio los rechazan. Los conflictos remotos quedan pendientes y solo se
registran en el log; todavía falta una resolución visible.
Pasaron cinco pruebas Flutter dirigidas y el análisis de los archivos
afectados; también pasaron dos pruebas SQL aisladas. Se simularon respuestas
perdidas, cambios de cuenta, edición posterior, archivado y conflicto. No
son pruebas reales contra Supabase ni cubren subida de imágenes de promoción.
Antes de activar falta coordinar el indicador con `SyncService` y todos los
caminos de escritura, revisar pendientes heredados e imágenes, resolver
conflictos en pantalla y probar concurrencia real.
Se preparó también, bajo el mismo indicador desactivado, la descarga de
promociones del administrador entre dispositivos. Una RPC de solo lectura
devuelve cada promoción con sus componentes en una instantánea coherente;
la actualización local se realiza en una transacción y conserva cambios
pendientes y revisiones locales más recientes. Rechaza composiciones
inválidas o componentes que faltan localmente y comprueba la sesión. La RPC
verifica al administrador y tiene EXECUTE revocado; no cubre acceso de
personal. Esta garantía exige que todas las escrituras remotas de promociones
sean atómicas: los clientes antiguos todavía escriben por separado. La lista
inicial de productos conserva sus límites y comportamiento existentes.
Las pruebas usan respuestas HTTP simuladas y PostgreSQL aislado; faltan
pruebas reales de concurrencia, rendimiento con varias promociones y
sincronización completa entre dispositivos. La pantalla de cobro de
personal sigue sin conectar; no aplicar el SQL ni habilitar personal.
Se ampliaron las pruebas aisladas: una descarga antigua que termina después
de otra más reciente no reemplaza su promoción ni componentes; dos editores
simulados con la misma revisión producen un conflicto para el segundo y se
conserva la edición del primero. También se probó el archivado en la lectura,
el cambio de imagen tras una respuesta perdida y la recuperación de una
solicitud tras cerrar y reabrir SQLite. Pasaron cuatro pruebas Flutter, dos
SQL aisladas y el análisis dirigido. Las imágenes y el servidor HTTP se
simularon; la prueba SQL intercaló las operaciones secuencialmente y la
reapertura verificó la cola, no un reinicio completo de la aplicación.
No se probó concurrencia PostgreSQL real ni se modificó Supabase o dispositivos.
El usuario indicó que continuará mañana con las pruebas reales de concurrencia.
Preparar primero un entorno de prueba aislado y acordar cualquier cambio
remoto o en dispositivos antes de ejecutarlo; mantener desactivada la
integración experimental y no aplicar las políticas pendientes en producción.
El usuario autorizó la limpieza local concreta: se eliminaron la SQLite
`integral_pos_v1.db` y `shared_preferences.json` de la app en Windows, y se
limpiaron los datos internos del paquete en M2004J19C. Se verificó la ausencia
de los dos archivos Windows y de las carpetas internas de bases y preferencias
en Android. No se tocaron archivos externos ni cachés anteriores de Windows,
ni los datos del A60L. Los pendientes del teléfono no pudieron inspeccionarse
antes de la limpieza.
Se preparó [business_reset_diagnostic.sql](supabase/business_reset_diagnostic.sql)
para contar registros y dependencias sin devolver datos personales. Se probó
en PostgreSQL aislado con billares múltiples y referencias cruzadas. El usuario
lo ejecutó: hay una configuración, tres jugadores, cuatro productos, dos
proveedores, cuatro compras, 34 ventas, 11 mesas, siete torneos y otros datos
operativos. Los cuatro conteos de relaciones cruzadas inspeccionadas fueron
cero. La consulta no demuestra ausencia de datos de otros billares ni de
cuentas de autenticación de jugadores. Una segunda consulta reportó cero
registros de otros billares en las tablas revisadas y tres jugadores vinculados
a cuentas Auth. El borrador local
[business_reset_plan.sql](supabase/business_reset_plan.sql) se probó en
PostgreSQL aislado: conserva cuentas y Storage y revierte si cambian los
conteos, el ámbito o la identidad. El usuario autorizó ejecutarlo tras la
limpieza local y lo ejecutó. El diagnóstico posterior reportó cero en todos
los conteos operativos y una configuración. Las cuentas Auth y Storage no
estaban incluidos en el borrado; las sesiones reales siguen sin probarse.

## Implementado en el cliente

- [AccountStorage](lib/core/storage/account_storage.dart) selecciona un ámbito
  de cuenta y billar, exige reiniciar para cambiar de sesión y rechaza el acceso
  al almacenamiento cuando cambia la sesión.
- [DatabaseHelper](lib/core/database/database_helper.dart) abre SQLite separado
  por cuenta y billar. La migración verifica el propietario, copia la base
  anterior y conserva el archivo original. Las transacciones aisladas se
  comprueban antes de confirmarse.
- Cada base aislada nueva registra su cuenta y billar en SQLite. Antes de abrir
  una base existente se verifica esa identidad, incluso si Windows interpreta
  dos nombres de archivo como iguales. Una copia anterior con propietario
  verificado puede incorporar la identidad al abrirse; una base aislada sin
  ninguna identidad verificable se rechaza y se conserva para revisión.
- [PreferencesService](lib/core/storage/preferences_service.dart) separa las
  preferencias por ámbito y permite importar los valores anteriores después
  de verificar el propietario. Conserva una copia inicial de ajustes sin el
  PIN; la importación del PIN utiliza las preferencias originales verificadas.
- El inicio y el login activan el ámbito antes de abrir la aplicación. Tras una
  vinculación online válida, el propietario puede reabrir su base existente
  sin conexión. La primera vinculación requiere conexión.
- Los errores al descargar configuración ya no se tratan como si el negocio no
  existiera. La configuración inicial confirma primero el guardado remoto.
- Las compras antiguas sin billar y las ventas rápidas antiguas sin identidad
  se conservan, pero no se asignan ni sincronizan automáticamente.
- La cola [OwnerTransactionOutbox](lib/core/services/owner_transaction_outbox.dart)
  conserva las solicitudes de ventas y compras ante una respuesta perdida.
  Los envíos antiguos cuyo resultado remoto es incierto no se pueden identificar
  automáticamente.
- Las nuevas imágenes de productos y logos se suben a rutas encabezadas por el
  billar, con nombres aleatorios. Las cargas capturan y verifican la sesión;
  el borrado de imágenes de productos solo acepta URLs del proyecto y rutas
  del billar actual. Las imágenes antiguas fuera de ese ámbito se conservan.
  Las cargas de avatares también fijan y comprueban la sesión; la sincronización
  de jugadores ya no incluye el nombre de la persona en el nombre del archivo.
  Las referencias nuevas siguen siendo URLs estables; no se guardan firmas
  temporales.
- [PrivateImageService](lib/core/services/private_image_service.dart) descarga
  imágenes del proyecto con la sesión capturada, verifica cuenta y billar y
  rechaza redirecciones. Guarda hasta 100 imágenes de hasta 5 MiB cada una en
  la SQLite aislada; ante un fallo de conexión puede leer la copia de la misma
  cuenta y billar, pero no ante una respuesta de acceso denegado. La caché no
  está cifrada y el acceso offline no puede detectar revocaciones remotas.
  Las vistas, tickets e informes usan el lector compartido. Las URLs externas y
  rutas antiguas `products/` y `logos/` siguen usando lecturas públicas sin
  credenciales hasta resolver su migración o eliminación. La caché compartida
  utilizada por versiones anteriores no se ha borrado de los dispositivos.

**Dependencia importante:** el usuario instaló `sync_owner_sale`,
`sync_owner_purchase` y `archive_provider_idempotent` y verificó sus permisos
y estructura, pero aún no se han probado desde sesiones reales. Una consulta
anterior confirmó que `resolve_product_stock_conflict`, `record_staff_sale` y
`can_access_private_image` no estaban instaladas.

## Diagnóstico de Supabase

El usuario ejecutó los diagnósticos de solo lectura
[owner_sync_schema_diagnostic.sql](supabase/owner_sync_schema_diagnostic.sql) y
[account_isolation_diagnostic.sql](supabase/account_isolation_diagnostic.sql).
Indicó previamente que no había ejecutado los scripts modificadores de
personal ni de origen de ventas.

- La inspección mostró las tablas de membresías y configuración, y los campos
  de ventas y compras necesarios para el borrador transaccional. Las cuatro
  columnas `id` de cabeceras y detalles son `GENERATED BY DEFAULT AS IDENTITY`.
- Existen políticas permisivas amplias y una restricción que comprueba si el
  usuario es administrador de **algún** billar, no necesariamente del billar
  de la fila. Un administrador activo podría acceder a datos de otro negocio.
- La existencia de la tabla y los campos no demuestra por sí sola que la
  membresía administradora correcta sea activa y visible desde la sesión real.
- Los activos de Storage también requieren revisión: algunas imágenes usan
  rutas compartidas y URLs públicas.
- Se preparó [remote_security_diagnostic.sql](supabase/remote_security_diagnostic.sql)
  para revisar metadatos de RLS, políticas, permisos, funciones privilegiadas,
  triggers y buckets de imágenes sin leer filas de negocio. El usuario lo
  ejecutó en el proyecto real: las 22 tablas reportadas tienen RLS habilitado,
  pero existen privilegios anónimos y políticas de Storage para `public`.
  Los tres buckets de imágenes reportados son públicos. Los privilegios por
  sí solos no demuestran acceso efectivo cuando RLS restringe una operación.
  No hay conexión directa de base disponible desde aquí.
- El usuario eligió que todas las imágenes sean privadas. Se preparó
  [private_image_storage_partial.sql](supabase/private_image_storage_partial.sql)
  con políticas por billar, roles y avatar propio, probadas en PostgreSQL
  aislado. El borrador permite además al personal de jugadores leer el logo
  de su billar. **No ejecutarlo:** pueden existir referencias antiguas sin
  billar; también faltan pruebas con las políticas reales, el cliente y
  dispositivos reales antes de hacer privados los buckets.
- El usuario compartió las políticas actuales de `storage.objects`. Una
  política permisiva de inserción para `public` acepta cualquier ruta de
  `player_avatars`; la restricción anterior se aplica solo a `authenticated`.
  La consulta posterior confirmó que RLS está activo y `anon` tiene privilegios
  SELECT e INSERT sobre la tabla. Por tanto, las políticas y permisos de base
  permiten esa inserción anónima; no se ha verificado el comportamiento de la
  API de Storage con una solicitud real. El borrador bloquea esa inserción en
  una prueba PostgreSQL aislada que reproduce las expresiones reportadas.
- Se preparó la mitigación independiente
  [anonymous_avatar_insert_guard.sql](supabase/anonymous_avatar_insert_guard.sql):
  solo restringe inserciones del rol `anon` en el bucket de avatares, no cambia
  lecturas ni demás buckets. La prueba aislada comprobó rechazo anónimo,
  inserción de administrador, otros buckets e idempotencia. La consulta real
  confirmó que `authenticated` no hereda `anon` y que no existe todavía una
  política de ese nombre. El usuario ejecutó la mitigación en el proyecto
  actual y confirmó mediante consulta que existe como política restrictiva
  `INSERT` para `anon` con la condición prevista. Aún no se ha probado mediante
  la API de Storage real; las imágenes siguen siendo públicas.

**No ejecutar los demás archivos `*_partial.sql` sin revisión y autorización.**
El guard de identidad, el aislamiento por billar, las RPC del propietario, el
archivado de proveedores y los controles de stock aplicados no constituyen una
protección integral; los borradores de personal y Storage siguen pendientes.

## Orden candidato (no ejecutar todavía)

El orden siguiente es solo una guía para terminar el preflight, no una
autorización de despliegue:

1. Verificar las migraciones base existentes; no volver a ejecutar
   `add_player_registration.sql` sin revisar sus efectos sobre datos y
   membresías.
2. Revisar duplicados y valores existentes antes de aplicar
   `add_staff_account_fields.sql` o `add_sales_origin.sql`; no habilitar la
   creación de personal en esta etapa.
3. El usuario aplicó `business_owner_guard_partial.sql` y después
   `owner_business_scope_partial.sql`. Este par y su idempotencia se probaron
   en PGlite; el segundo precedió a las políticas de módulos de personal.
4. El usuario instaló las RPC del propietario, de archivado de proveedores y
   los dos scripts de stock; falta validar las operaciones reales. El guard
   rechaza actualizaciones de stock que no incrementen la revisión, incluidas
   las de versiones anteriores de la aplicación.
5. Las políticas y RPC de personal requieren su propio despliegue coordinado
   con la aplicación. No ejecutarlas mientras la función de personal siga
   deshabilitada.
6. Aplicar Storage privado después de su propia validación: resolver todas
   las referencias antiguas y comprobar imágenes autenticadas, tickets y
   operación offline. No necesita esperar todas las mejoras de jugadores,
   caja o Compras; sí requiere clientes compatibles y revisar las políticas
   reales. Al hacer privados los buckets, las URLs públicas antiguas dejan
   de ser un mecanismo válido de acceso.

Faltan resultados actuales del preflight remoto, incluida la detección de
valores incompatibles y la resolución de imágenes antiguas. La conexión de
Database Client no está disponible directamente desde aquí.

El usuario confirmó en el proyecto actual una configuración, sin billares
duplicados, identidades vacías, membresías sin configuración ni propietarios
con varias configuraciones; la configuración tiene administrador activo.
Existe un índice único por `user_id`. Tras autorizar y aplicar el guard de
identidad, el usuario verificó una identidad registrada y coincidente, el
trigger y el índice instalados y un administrador activo. Tras aplicar el
alcance por billar verificó 22 políticas de bloqueo anónimo, tres bloqueos de
escritura directa en membresías y un administrador activo. No se han probado
esos controles desde sesiones reales. También confirmó la instalación de ambas
RPC de propietario, sus dos columnas e índices y la tabla de solicitudes; el
rol anónimo no puede ejecutarlas y `authenticated` sí. Después instaló la RPC
de archivado, su tabla de solicitudes y `providers.is_active` y confirmó que
solo `authenticated` puede ejecutar la función. Falta validar su funcionamiento
real y las demás protecciones. El usuario instaló después el guard de stock y
verificó la columna de revisión, dos triggers habilitados y ninguna revisión
nula. Instaló después la conciliación y verificó la RPC, la auditoría con RLS
y que solo `authenticated` puede ejecutar la función. Aún no se han probado
ventas, compras y demás operaciones reales con esas protecciones.

## Validación realizada

- El 15 de noviembre de 2026 pasó la suite completa local: 75 pruebas Flutter,
  16 pruebas PostgreSQL aisladas y 14 pruebas TypeScript de Edge. Tras corregir
  un aviso del test de cierre de sesión, esa prueba volvió a pasar. El análisis
  completo no reportó errores ni advertencias; permanecen tres avisos
  informativos previos de `BuildContext` en informes.
- Tras instalar la RPC de proveedores pasaron tres pruebas PostgreSQL aisladas
  de stock y archivado y dos pruebas Flutter de sincronización y diálogo de
  conflictos. No validan el proyecto remoto ni las versiones instaladas.
- La herramienta de base de datos no encontró una conexión activa. No se
  consultó ni modificó Supabase desde aquí. El usuario ejecutó la consulta
  agregada de membresías: una configuración, un billar, un propietario y una
  configuración con administrador activo y sin cambio de contraseña pendiente.
  Esto no valida los permisos desde una sesión real.
- El diagnóstico de Storage ejecutado por el usuario indica tres buckets
  públicos: 18 objetos en rutas compartidas de productos, 12 avatares de los
  cuales uno no tiene carpeta y ningún objeto en promociones. Ese diagnóstico
  es anterior a la limpieza y al logo nuevo descritos en el estado.
- El usuario seleccionó el proyecto Supabase actual y autorizó actualizar el
  teléfono M2004J19C sin borrar datos. Después autorizó abrir la app y actualizar
  el APK con la corrección del logo; las comprobaciones posteriores están
  descritas en el estado.
  El proyecto de pruebas no está separado del actual. Revisar y obtener
  aprobación para cada cambio remoto concreto antes de aplicarlo.
- Pasaron 23 pruebas Flutter dirigidas de migración, aislamiento, inicio,
  offline simulado, sesión, sincronización y portal de jugador.
- Pasaron las pruebas aisladas de PostgreSQL para identidad del negocio,
  restricciones por billar y sincronización transaccional idempotente.
- Tras agregar la comprobación de identidad SQLite pasaron seis pruebas
  dirigidas de aislamiento, migración y arranque en Windows; también pasó el
  análisis estático de los archivos afectados.
- Se corrigió en los borradores la incompatibilidad entre las restricciones del
  propietario y las políticas de personal para inventario, ventas y compras.
  Cinco pruebas PostgreSQL aisladas verificaron las restricciones previas, el
  acceso por módulo y el rechazo de un orden incorrecto; una de ellas ejecuta
  juntos los borradores de propietario y personal. Siguen sin desplegarse.
- Se amplió la prueba combinada para instalar primero
  `business_owner_guard_partial.sql` y después
  `owner_business_scope_partial.sql`, ejecutando ambos más de una vez antes
  de instalar las políticas de módulos. También pasaron en conjunto las
  pruebas aisladas de transacciones y Storage privado: cinco pruebas dirigidas
  en total. Esto valida ese orden sobre fixtures PostgreSQL, no sobre el
  esquema real de Supabase.
- Los borradores ahora activan RLS y bloquean el rol anónimo en sus tablas,
  exigen una membresía del propietario para archivar proveedores y rechazan
  productos ajenos o ausentes al sincronizar ventas y compras. Un producto aún
  no subido debe sincronizarse antes de que su venta o compra pueda completarse.
  Siete pruebas PostgreSQL aisladas verificaron estos controles y las políticas
  de personal; no sustituyen las pruebas con Supabase real.
- Se añadió restricción de lectura y bloqueo de escrituras directas a
  membresías en el borrador de propietario. La función Edge preparada ya no
  autoriza al propietario sin membresía activa o con contraseña pendiente;
  las cuatro pruebas de permisos pasaron. No se ha desplegado.
- El análisis estático de los archivos integrados no reportó problemas.
- Compilaron Windows y Android en modo **debug**. No son versiones verificadas
  para uso con datos reales; el estado de instalación posterior se indica arriba.
- La migración de SQLite y el arranque offline se probaron en Windows con FFI y
  servicios simulados, no en Android ni contra el proyecto Supabase real.
- Se probaron con servicios simulados la descarga autenticada, el aislamiento
  por cuenta, la caché offline, el rechazo de redirecciones y cambios de
  sesión. Pasaron las pruebas dirigidas de imágenes, portal, tickets y PDF.
  El borrador de Storage se probó en PostgreSQL aislado junto con las políticas
  de módulos de personal. No demuestra el comportamiento de las políticas
  existentes del proyecto real. El análisis de los archivos afectados reportó
  tres avisos informativos previos sobre `BuildContext` en informes.
- Las compilaciones debug de Windows y Android volvieron a pasar tras integrar
  las imágenes. Posteriormente se instalaron y probaron parcialmente como se
  indica arriba; Gradle mostró avisos de futuras actualizaciones.
- La prueba [owner_login_logo_test.dart](test/owner_login_logo_test.dart)
  reprodujo que el primer inicio de administrador no restauraba el logo remoto.
  Tras corregir [login_page.dart](lib/features/auth/presentation/pages/login_page.dart)
  pasaron esa prueba, `staff_login_page_test.dart` y
  `owner_storage_startup_test.dart`, además del análisis de los archivos
  modificados. El APK Android instalado incluye la corrección; el EXE Windows
  abierto se compiló antes de ella y no se ha recompilado.

Se intentó iniciar el emulador Android en modo de solo lectura, pero falló. Su
registro indicó `Deleting snapshot default_boot`; la carpeta de la instantánea
seguía existiendo, pero no se verificó su integridad. No se modificó el teléfono
conectado en ese intento. No volver a usar o borrar esa instantánea sin revisar
su estado.

## Siguientes pasos históricos (anteriores a la activación del piloto)

Esta lista conserva el contexto de aquella etapa, **no es la cola vigente**.
Para continuar usar exclusivamente los pendientes del punto de reanudación
al principio del documento; no repetir estos despliegues ni la privatización.

1. Completar los módulos restantes de personal y la recuperación posterior de
   costos para informes. Contraseña, portal y venta rápida ya están integrados
   localmente, pero hay que validar Auth, Edge, RPC y políticas. El usuario
   autorizó después usar el proyecto actual conservando sus datos: comenzar
   por el preflight de solo lectura y no ejecutar allí pruebas que reconstruyen
   o limpian tablas. El acceso normal y la gestión siguen deshabilitados;
   no desplegar borradores por separado.
2. Probar cargas, lecturas, tickets y caché de imágenes contra Storage real;
   resolver referencias antiguas y revisar políticas antes de pedir autorización
   para privatizar buckets. No ejecutar aún el borrador de Storage privado.
3. Android: sesión del propietario, base aislada y reapertura offline
   verificadas en M2004J19C; el usuario confirmó que también se conserva el logo
   sin conexión. El A60L no se abrió. Windows se recompiló y se abrió la versión
   nueva; el panel y el logo se ven con la sesión local existente. Falta una
   prueba de primer inicio con preferencias vacías, sin borrar datos de la
   instalación actual.

El repositorio contiene numerosos cambios previos y archivos no versionados;
no revertirlos ni sobrescribirlos sin revisar. Las pruebas SQL aisladas usan
`@electric-sql/pglite` y no equivalen a una prueba en Supabase real.

### Validación móvil y caché offline del logo (16/11/26)

- La instalación inicial del APK informó que Flutter desinstalaba la versión
  anterior; la inspección posterior encontró el paquete sin base local ni
  preferencias. El usuario eligió continuar como instalación limpia, volvió a
  iniciar sesión y los datos del negocio se restauraron. Las actualizaciones
  siguientes se hicieron con `adb install -r` y conservaron esa nueva base.
- En Android, el panel y los datos abrían sin conexión, pero el logo no. Los
  logs identificaron el límite de `CursorWindow` al leer logos grandes como
  BLOB. Además, las rutas públicas antiguas usaban `Image.network` y no se
  guardaban para uso offline.
- La caché ahora guarda imágenes pequeñas en SQLite y las mayores de 512 KiB
  en archivos separados por cuenta y billar; también envía las rutas públicas
  antiguas por el cargador con caché. Los archivos grandes siguen limitados a
  5 MiB por imagen y 100 entradas por ámbito.
- Pasaron diez pruebas dirigidas de sesión/aislamiento y las pruebas de caché,
  imagen pública antigua y restauración del logo. El análisis de los dos
  archivos de caché no encontró problemas. Las compilaciones debug de Windows
  y Android pasaron; Gradle mostró avisos de futuras actualizaciones.
- El usuario confirmó en M2004J19C que los datos y el logo aparecen en línea y
  que el logo se conserva tras cerrar y reabrir en modo avión. La app Windows
  recompilada se abrió después de cerrar la instancia anterior y muestra el
  panel y el logo. Entró con la sesión/preferencias ya existentes; esto no
  sustituye una prueba de primer inicio en un perfil Windows limpio.

### Preflight local para habilitar personal (16/11/26)

- Pasaron 13 pruebas Flutter de acceso, formularios, creación, login, gestión y
  colas del personal.
- Pasaron 27 pruebas Node/PostgreSQL aisladas para identidad, creación,
  permisos por módulo, inventario, compras, ventas y recuperación idempotente
  de solicitudes Edge. Se instaló `@electric-sql/pglite` 0.5.16 localmente sin
  modificar manifiestos del proyecto.
- Estos resultados no prueban Auth, permisos ni RPC contra Supabase real. La
  sección y las acciones Edge siguen deshabilitadas; el cliente no conecta la
  venta del personal a `record_staff_sale`, y las dos RPC de personal siguen
  sin permiso de ejecución. No habilitar roles todavía.
- Para continuar hace falta un proyecto Supabase de pruebas separado, cuentas
  de propietario y personal de prueba y una validación coordinada del esquema,
  funciones Edge, políticas por módulo, creación/revocación de cuentas y ventas.
  No se hicieron cambios remotos en esta sesión.

### Integración local del cobro de personal

- Los diagnósticos compartidos por el usuario corresponden al proyecto actual,
  no a un proyecto de pruebas. Confirman RLS y restricciones del propietario,
  pero no demuestran los permisos efectivos de una sesión de personal. No
  confundir políticas permisivas amplias con acceso efectivo: también aplican
  las políticas restrictivas. No se ejecutó SQL modificador ni se desplegó Edge.
- Se añadió
  [staff_quick_sale_checkout.dart](lib/features/quick_sale/data/staff_quick_sale_checkout.dart)
  para unir autorización, cola persistente, envío a `record_staff_sale` y
  conciliación del comprobante. Antes de cobrar o recuperar exige membresía
  activa de personal, módulo `quick_sale`, contraseña cambiada y el mismo
  ámbito de sesión. Los errores se propagan sin confirmar una venta local.
- La recuperación reutiliza la solicitud pendiente; si el servidor ya confirmó
  el identificador de venta, no vuelve a enviarla. El inventario local se toma
  del comprobante autoritativo, sin ejecutar el descuento del propietario.
- Las pruebas dirigidas cubren cobro, pérdida de respuesta de venta y
  comprobante, recuperación sin duplicados, acceso revocado o sin módulo,
  contraseña pendiente, falta de conexión y cambio de ámbito.
  Pasaron nueve pruebas Flutter, incluidas las colas, conciliación y bloqueo
  de personal existentes y una regresión de sincronización del propietario.
- Esta integración es de la capa de datos: todavía no está conectada a
  `QuickSalePage`. El login y las acciones Edge de personal siguen bloqueados.
  La conexión posterior a una pantalla separada con permisos se documenta
  al final; `QuickSalePage` sigue siendo el flujo del propietario.

### Catálogo de venta del personal sin costos

- Se añadió
  [staff_sale_catalog_repository.dart](lib/features/quick_sale/data/staff_sale_catalog_repository.dart),
  que consulta únicamente `staff_sale_products` con el token y billar capturados.
  Comparte con el cobro la comprobación de membresía, módulo `quick_sale`,
  contraseña cambiada y ámbito de sesión. No usa el repositorio ni la
  sincronización del propietario; tampoco guarda el catálogo en SQLite.
- El resultado usa
  [StaffSaleProduct](lib/features/quick_sale/domain/entities/staff_sale_product.dart),
  un modelo sin costos ni filas remotas sin filtrar. Rechaza productos de otro
  billar, duplicados, importes no válidos y respuestas malformadas. Un error o
  una revocación no devuelve un catálogo vacío ni una copia anterior como éxito.
- El borrador `staff_inventory_guards_partial.sql` calcula ahora en `stock`
  las unidades vendibles de presentaciones y promociones, en lugar de su
  stock bruto. Agrupa componentes repetidos y deja sin disponibilidad las
  relaciones incompletas, archivadas, inválidas o de otro billar. Esto no reserva
  existencias: la RPC de cobro sigue revalidándolas.
- Pasaron cuatro pruebas PostgreSQL aisladas de inventario, compras, ventas y
  restricciones del propietario, con reaplicación de los borradores. La prueba
  de catálogo verifica existencias de presentaciones/promociones y ausencia
  de costos, además de los controles de acceso.
- Pasaron 13 pruebas Flutter dirigidas de catálogo, cobro, recuperación,
  bloqueo de personal y regresión del propietario. El análisis estático de
  los cinco archivos Dart nuevos o afectados en este paso no encontró problemas.
- Al cerrar este paso faltaban la pantalla y la caché para reservas y
  conciliación. Su integración posterior se documenta a continuación.

### Caché aislada y pantalla de venta rápida del personal

- SQLite 50 agrega `staff_sale_catalog` y `staff_sale_cart`, separados de
  `products` y de las reservas del propietario, con claves por cuenta y billar.
  La migración desde 49 conserva los datos; también se conserva la migración
  de pendientes de 48. La caché no tiene costos ni convierte costos desconocidos
  en cero. Conserva revisiones de stock superiores y rechaza valores distintos
  para una misma revisión.
- La RPC del borrador devuelve además stock bruto, revisión y componentes
  agrupados, siempre sin costos. El cliente calcula la disponibilidad de
  presentaciones y promociones descontando su propio carrito. **Cambió el
  contrato del borrador no desplegado**: su recreación y despliegue deben ser
  coordinados con el cliente; no ejecutar este SQL por separado.
- La cola y la conciliación usan la caché de personal mediante
  `StaffQuickSaleOutbox.staffCache`. Mientras hay una solicitud pendiente no
  se edita el carrito. La confirmación aplica el stock autoritativo a esa
  caché, guarda la venta/comprobante y elimina carrito y pendiente en la misma
  transacción. No escribe ni descuenta el inventario del propietario.
- [StaffQuickSalePage](lib/features/quick_sale/presentation/pages/staff_quick_sale_page.dart)
  conecta catálogo, carrito persistente, diálogo de pago, cobro, recuperación
  del mismo identificador y comprobante con los nombres confirmados por el
  servidor. Comprueba permisos en operaciones, invalida el acceso al cambiar
  sesión y revalida al regresar a primer plano. Un carrito modificado durante
  el pago exige revisión aunque conserve el mismo total.
- La ruta de venta rápida ya evita enviar una cuenta con metadatos de personal
  a la pantalla de escritura del propietario. La pantalla de personal requiere
  `enableForIntegration: true`; la ruta normal conserva el valor `false`.
  El login, la resolución de acceso normal y las acciones Edge siguen
  bloqueados. No se habilitaron roles.
- La recuperación exige conexión y permisos vigentes. Los errores conservan
  el intento; no se ofrece descartar automáticamente una solicitud incierta
  ni anular una venta de personal. Un rechazo persistente requiere revisión:
  no se debe modificar la cola a mano para permitir otro cobro.
- Se generó un APK Android debug con este código, sin instalarlo. Gradle,
  AGP y Kotlin mantienen los avisos previos de futuras actualizaciones.
  No se hicieron cambios en Supabase ni en las instalaciones existentes.
- Validación final: pasaron 25 pruebas Flutter de caché, migración, pantalla,
  pago, carrito cambiado con el mismo total, pérdida de respuesta, recuperación
  al reabrir, revocación y regresiones de aislamiento/arranque offline del
  propietario. Pasaron cuatro pruebas PostgreSQL aisladas del contrato ampliado
  y sus políticas. El análisis de 14 archivos no encontró problemas; formato y
  `git diff --check` pasaron. Auth y las RPC se simularon en las pruebas Flutter:
  no se ha probado este flujo con cuentas reales ni en un dispositivo instalado.
- Al cerrar este paso faltaban el cambio obligatorio de contraseña, el portal
  y los permisos del resto de rutas/módulos, la recuperación posterior de costos
  para informes y las pruebas coordinadas con Auth/RPC/Edge en Supabase de pruebas.

### Contraseña obligatoria, portal y bloqueo de rutas de personal (16/11/26)

- El login y el arranque admiten personal únicamente con
  `enableStaffForIntegration: true`. Activan el almacenamiento por cuenta y
  billar sin migrar datos ni preferencias del propietario. El acceso normal,
  `AppRouter.onGenerateRoute` y la gestión Edge conservan sus gates cerrados.
  Las contraseñas se envían exactamente como se escribieron, incluidos espacios;
  solo se normaliza el identificador de acceso.
- [AuthAccessRepository](lib/features/auth/data/auth_access_repository.dart)
  captura la sesión y fija su token al resolver acceso o cambiar contraseña.
  Rechaza respuestas de una sesión sustituida, incluso si conserva usuario y
  token. Antes de cambiar la contraseña de personal exige membresía activa y
  cambio pendiente; después exige `{ok: true}` y vuelve a comprobar membresía,
  billar y que el cambio ya no esté pendiente.
- La pantalla obligatoria no permite volver atrás y ofrece cerrar sesión.
  Solo navega al portal después de confirmar el acceso con la misma sesión;
  ni un HTTP 200 malformado ni una revocación liberan la navegación.
- El borrador Edge extrae la operación en
  [password_change_workflow.ts](supabase/functions/player-admin/password_change_workflow.ts).
  Personal no se autoriza mediante filas de jugadores: valida su membresía,
  usuario, módulos y revisión; detiene la recuperación de la contraseña
  temporal antes de actualizar Auth. Los errores de consulta, recuperación,
  Auth o confirmación se notifican explícitamente. Se conservan y prueban los
  caminos de jugadores y encargados anteriores.
- El borrador
  [staff_account_creation_partial.sql](supabase/staff_account_creation_partial.sql)
  agrega `complete_staff_password_change`, ejecutable solo por `service_role`.
  Bloquea la membresía, comprueba identidad y revisión, exige recuperación
  temporal desactivada y confirma flag, nueva revisión y auditoría sin secretos
  en una transacción. Repetir una confirmación ya aplicada no duplica auditoría.
  Depende del esquema de personal, incluida `staff_revision`, todavía ausente
  en el diagnóstico del proyecto actual: **no ejecutar este cambio por separado**.
- [StaffRouteGate](lib/features/auth/presentation/pages/staff_route_gate.dart)
  intercepta las rutas de personal, incluidas rutas desconocidas o propias del
  administrador. Revalida sesión, membresía, billar y módulo al entrar y al
  regresar a primer plano; no monta pantallas del propietario. El portal muestra
  solo los módulos asignados: únicamente venta rápida puede abrirse; los demás
  aparecen deshabilitados como pendientes de integración. El resume de personal
  tampoco dispara la sincronización general del propietario.
- Validación final: **43 pruebas Flutter** en 20 archivos pasaron, incluidas
  las nuevas pruebas de contraseña exacta, sustitución de sesión, respuesta
  inválida, login, arranque con sesión guardada, contraseña obligatoria, portal,
  rutas directas, revocación del módulo y cierre de sesión. También pasaron las
  regresiones de venta rápida, aislamiento, jugador, encargado anterior y
  arranque online/offline del propietario.
- Pasaron **15 pruebas TypeScript** de flujos y permisos y **cuatro pruebas
  PostgreSQL aisladas**, incluida confirmación de contraseña, permisos de
  ejecución, revisión obsoleta, inactividad, rollback de auditoría e idempotencia.
  El análisis de 12 archivos Dart no encontró problemas; el formato de los
  archivos nuevos y `git diff --check` pasaron.
- Se compiló el APK Android debug final, **sin instalarlo**. Los avisos previos
  de Gradle/AGP/Kotlin siguen presentes. Edge pasó comprobación sintáctica con
  Node y pruebas de su lógica aislada; no se hizo type-check con Deno ni
  despliegue. Las pruebas Flutter simulan Auth/RPC y usan SQLite real temporal;
  no validan Supabase real ni un dispositivo con cuentas de personal.
- No se modificaron servicios remotos, cuentas, buckets ni instalaciones.
  **No habilitar roles todavía**: faltan los módulos restantes, recuperación
  posterior de costos, tratamiento seguro de rechazos persistentes de cobro y
  pruebas coordinadas en Supabase de pruebas antes de autorizar un despliegue.

### Destino autorizado y conexión pendiente (16/11/26)

- El usuario autorizó continuar los cambios en el **proyecto Supabase actual,
  conservando todos sus datos**, en lugar de usar un proyecto de pruebas
  separado. No autoriza borrados ni sustituye la validación previa a habilitar
  personal.
- Antes de modificar el proyecto hace falta repetir el preflight de solo
  lectura y contrastar el esquema, funciones y permisos con los borradores.
  Las comprobaciones en el proyecto actual deben preservar sus operaciones;
  no ejecutar allí pruebas que limpian o reconstruyen tablas.
- Inicialmente Database Client no tenía conexiones creadas. Después de que el
  usuario configuró el perfil `intappcomplete`, este ya aparece en el panel,
  pero las herramientas siguen devolviendo `Connection not found`, incluso
  al indicar la base `postgres` en una consulta de solo lectura. El usuario
  ejecutó `SELECT 1 AS conexion_ok` y se observó su resultado correcto en el
  editor: la conexión funciona en la interfaz, no en el enlace de herramientas.
  Los intentos de interacción con el editor se interrumpieron por entrada
  activa del usuario; no se forzó el control. No se encontraron los ejecutables
  Supabase/Deno en PATH ni variables de acceso de administración disponibles.
  No se ejecutó SQL modificador ni se desplegó Edge después de esta autorización.
- Para continuar el preflight remoto, configurar y seleccionar la conexión
  en el enlace de herramientas, o ejecutar las consultas de solo lectura
  desde la conexión ya operativa o el editor SQL de Supabase y compartir sus
  resultados. No compartir contraseñas, tokens ni claves de servicio en el chat.

### Diagnóstico remoto recibido y preflight de personal (16/11/26)

- El usuario compartió el resultado de
  [remote_security_diagnostic.sql](supabase/remote_security_diagnostic.sql)
  ejecutado sobre la conexión autorizada. Las 26 tablas reportadas tienen RLS
  habilitado, sin `FORCE ROW LEVEL SECURITY`. Se reportan las restricciones
  del propietario por billar, los bloqueos anónimos y las restricciones de
  escritura de membresías. Sus nombres y los indicadores resumidos no
  demuestran por sí solos sus expresiones ni el acceso de una sesión real.
- Los indicadores `anon_select/insert/update/delete: true` son privilegios
  de tabla: **no significan acceso efectivo ilimitado** cuando aplican las
  políticas restrictivas. Este resultado no es motivo para quitar dichas
  restricciones ni reemplazarlas por políticas permisivas.
- Se reportan las RPC de sincronización del propietario, archivado y
  conciliación de stock con ejecución para `authenticated`, no para `anon`,
  y los triggers de identidad y revisión de productos. No se repitió ninguna
  operación real de venta, compra ni ajuste de stock.
- No aparecen las cinco tablas de solicitudes, auditoría y conciliación de
  personal esperadas por los borradores. Tampoco aparecen sus funciones
  `SECURITY DEFINER` en la lista correspondiente. El diagnóstico general no
  enumera columnas ni funciones no privilegiadas: no permite confirmar
  `staff_revision` ni detectar todos los despliegues parciales.
- Los tres buckets de imágenes siguen públicos. Se reporta
  `deny_anonymous_avatar_insert`; el resumen no muestra las condiciones de las
  políticas de Storage ni valida su API. No se cambió la privacidad de buckets.
- Se preparó
  [staff_rollout_diagnostic.sql](supabase/staff_rollout_diagnostic.sql):
  una consulta de solo lectura con columnas/tipos/defaults, tablas y RLS,
  firmas/retornos/grants de funciones de personal, restricciones e índice de
  usuario y expresiones de las políticas de membresías. Agrega únicamente
  conteos de usuarios incompatibles, duplicados normalizados, roles, nombres,
  puestos y módulos; no devuelve filas ni identificadores de cuentas.
- Pasaron dos pruebas PostgreSQL aisladas: el diagnóstico funciona sin las
  columnas nuevas, detecta datos incompatibles, no devuelve los valores de las
  cuentas de prueba ni altera sus filas, y distingue permisos de funciones
  ausentes frente al esquema preparado. También pasó la regresión de
  creación/cambio de contraseña. El SQL modificador de estas pruebas se ejecuta
  **solo en PGlite**, nunca en el proyecto actual.
- El usuario ejecutó después el diagnóstico específico: confirmó cero filas
  de personal, cero incompatibilidades y duplicados normalizados, los campos
  base con tipos/defaults previstos, las dos restricciones validadas y el
  índice único de usuario. En ese diagnóstico `staff_revision`, las cinco
  tablas de personal y las 13 funciones consultadas estaban ausentes. Las expresiones de
  lectura de membresías permiten la fila propia o al administrador del mismo
  billar; las políticas restrictivas reportadas bloquean escrituras directas
  y acceso anónimo.
- Se actualizó
  [add_staff_account_fields.sql](supabase/add_staff_account_fields.sql)
  para preparar también `staff_revision bigint NOT NULL DEFAULT 0`, sin
  funciones, cuentas, grants ni políticas nuevas. En el esquema reportado,
  los otros campos, restricciones e índice ya existen. El script es
  transaccional y limita la espera de bloqueos a tres segundos y la duración
  de cada sentencia a 30 segundos. Si una ejecución manual falla, ejecutar
  `ROLLBACK` y revisar el error; no continuar con otro script.
- Pasaron seis pruebas PostgreSQL aisladas después de este ajuste:
  preparación repetida sin cambios de permisos ni creación de personal,
  rollback ante datos incompatibles, diagnóstico, creación/contraseña,
  políticas de módulos, inventario, ventas y restricciones del propietario.
  La compatibilidad aislada no demuestra aún la aplicación en el proyecto real.
- El usuario ejecutó después el bloque acotado de preparación de revisión y
  compartió su verificación del proyecto actual (16/11/26, 13:42):
  `staff_revision`, tipo `bigint`, `is_nullable = NO`, `column_default = 0`.
  Queda confirmada la columna remota; este cambio no crea cuentas, funciones,
  permisos ni políticas de personal. No demuestra todavía el funcionamiento
  de los flujos completos ni una validación de datos operativos reales.
- La preparación base de campos queda confirmada. Siguen pendientes los
  módulos locales restantes y el despliegue coordinado de funciones,
  políticas y Edge con sus verificaciones. No desplegar los borradores por
  separado ni habilitar personal todavía.

### Inventario de consulta y preparación de proveedores (16/11/26)

- Alcance confirmado por el usuario: **Inventario solo consulta** de productos,
  costos y existencias; **Compras permite registro y gestión auditada de
  proveedores, sin cancelaciones**. Esto define el alcance requerido, no
  significa que Compras ya esté integrado ni que se hayan habilitado permisos.
- Se integró
  [StaffInventoryPage](lib/features/inventory/presentation/pages/staff_inventory_page.dart)
  al portal y a la ruta de inventario exclusivamente bajo integración explícita.
  Exige el módulo `inventory`; tener `purchases` o `reports` no abre esta
  pantalla. Venta rápida conserva sus permisos independientes. El acceso
  normal sigue cerrado y el resto de los módulos del portal está deshabilitado.
- La pantalla consulta productos activos, muestra precio, costo y stock
  registrados, y filtra por nombre, código y categoría. No permite altas,
  edición, ajustes ni cancelaciones. El banner distingue el stock registrado
  de la disponibilidad vendible: no descuenta reservas ni calcula existencias
  de presentaciones o promociones a partir de sus bases o componentes.
- [StaffInventoryRepository](lib/features/inventory/data/repositories/staff_inventory_repository.dart)
  hace exclusivamente lecturas online, con columnas explícitas y filtro por
  billar. Pagina por ID ascendente hasta una página vacía, incluso si el servidor
  devuelve páginas menores al límite solicitado. Rechaza productos de otro
  billar, respuestas inválidas, IDs repetidos/desordenados y costos desconocidos
  o inválidos; no los convierte a cero. Admite stock negativo finito como valor
  registrado, sin reinterpretarlo como autorización para vender.
- Revalida módulo y membresía antes y después de la lectura; fija el token y
  comprueba sesión y generación después de cada espera. Al actualizar, reanudar,
  cambiar sesión o fallar una consulta, retira los datos anteriores. No conserva
  costos en SQLite, preferencias ni caché de venta; tampoco utiliza el
  repositorio, la pantalla ni la sincronización general del propietario.
- Para proveedores se preparó
  [staff_provider_operations_partial.sql](supabase/staff_provider_operations_partial.sql):
  crea solicitudes y auditoría aisladas y la RPC
  `apply_staff_provider_operation` para alta, edición completa y archivado,
  incluyendo las relaciones con productos del mismo billar. El archivado
  conserva las relaciones y el registro histórico; no elimina proveedores ni
  cancela compras.
- Esa RPC exige identidad de personal en `app_metadata`, billar coincidente,
  membresía activa, contraseña cambiada y módulo `purchases`. Bloquea la
  membresía, la solicitud y el proveedor; comprueba productos bajo bloqueo.
  El UUID, actor y payload fijan la operación: repetirla devuelve exactamente
  el comprobante original y no duplica cambios ni auditoría; modificar la
  solicitud o repetirla después de revocar acceso produce error. La auditoría
  guarda actor, operación y estados anterior/posterior, solo visibles al
  administrador del billar. Un fallo de auditoría revierte toda la operación.
- El futuro cliente debe persistir UUID, ID de proveedor y payload completo
  **antes de enviar** y conservarlos si no puede confirmar la respuesta. El
  comprobante de una repetición corresponde a la operación original, no
  sustituye una consulta del estado actual. La RPC queda sin ejecución para
  `PUBLIC`, `anon` y `authenticated`; no se conectó todavía a una pantalla.
  El diagnóstico de despliegue incluye ahora esta función y sus dos tablas.
- Validación: **48 pruebas Flutter en 22 archivos**, incluidas consulta paginada,
  costos, datos inválidos, sesión, revocación, filtros, error HTTP, respuesta
  malformada y ausencia de escrituras en inventario local. También pasaron
  las regresiones de contraseña, login/arranque, venta rápida, jugador,
  encargado anterior y propietario online/offline.
- Pasaron **cuatro pruebas PostgreSQL aisladas**: permisos de compras y
  proveedores con la nueva RPC, inventario, archivado del propietario y
  diagnóstico. Comprueban aislamiento, permisos cerrados por defecto,
  identidad confiable frente a `user_metadata`, payload inválido, repetición,
  cambio de actor, revocación, auditoría y rollback. Estas pruebas solo usan
  PGlite; no modifican el proyecto actual.
- El análisis de siete archivos Dart no encontró problemas y el APK Android
  debug compiló **sin instalarse**. Permanecen los avisos previos de
  Gradle/AGP/Kotlin. No se hicieron despliegues, cambios de cuentas remotas,
  instalaciones ni cambios en buckets.
- **Compras continúa pendiente y bloqueada**: falta registrar compra,
  detalles, movimientos, costos y revisiones de stock en una transacción
  auditada e idempotente, y conectar su cliente de personal con recuperación
  persistente, proveedores e historial sin cancelaciones. No reutilizar la
  pantalla ni las RPC exclusivas del propietario como atajo. Después siguen
  los otros módulos y las verificaciones coordinadas de SQL, políticas y Edge;
  no habilitar roles todavía.

### Registro transaccional de compras y recuperación persistente (16/11/26)

- Se completó el **núcleo de registro y recuperación**, no la pantalla ni el
  módulo completo. Compras continúa bloqueado en el portal y en sus rutas;
  no se habilitó el acceso normal de personal ni se desplegó SQL o Edge.
- El borrador
  [staff_purchase_recording_partial.sql](supabase/staff_purchase_recording_partial.sql)
  prepara `record_staff_purchase`, solicitudes privadas y auditoría para el
  administrador del billar. La ejecución permanece revocada para `PUBLIC`,
  `anon` y `authenticated`. El diagnóstico de despliegue incluye ahora esta
  función y sus dos tablas.
- La RPC exige identidad de personal en `app_metadata`, billar coincidente y
  membresía activa con módulo `purchases` y contraseña ya cambiada. El cliente
  envía UUID, proveedor opcional, referencia, origen del dinero y detalles;
  cada detalle fija producto, cantidad, costo por unidad, padre y piezas por
  presentación. El servidor calcula total, fecha y nombres y atribuye la compra
  al usuario de la membresía, con actor Auth inmutable en la auditoría.
- Rechaza productos o proveedores ajenos/inactivos, promociones, cantidades
  no positivas, costos inválidos, detalles repetidos y campos extra, incluidas
  cancelaciones o nombres suplantados. Una presentación cuyo padre o número
  de piezas cambió no se interpreta silenciosamente con la conversión nueva.
  Los desbordamientos y cantidades que no pueden incrementar el stock
  representado provocan error y rollback, no éxito sin efecto.
- Bloquea membresía, solicitud, proveedor y productos afectados. Los productos
  y sus presentaciones conocidas se bloquean por ID ascendente; un producto
  solicitado que aparece después de ese bloqueo no puede confirmarse sin
  haber quedado incluido. Compra, detalles, movimientos, costos, revisiones y
  auditoría se confirman juntos o se revierten juntos.
- Las presentaciones incrementan el stock del producto base y convierten el
  costo a pieza; no incrementan su propio stock bruto. Se actualiza el costo de
  las presentaciones conocidas y sus revisiones, conservando el stock bruto.
  Como en el registro actual del propietario, se usa **último costo de compra**,
  no promedio: si varias líneas afectan una misma base, prevalece el costo
  convertido de la última línea. No se modifican precios de venta.
- El comprobante incluye la cabecera, detalles canónicos y stock/costo/revisión
  anterior y posterior. Un costo anterior desconocido permanece `null`; un
  costo nuevo cero solo corresponde a una compra explícitamente con costo cero.
  Repetir el mismo UUID y payload devuelve el comprobante original, incluso
  después de operaciones posteriores, sin volver a afectar inventario. No es
  una consulta del stock actual ni debe aplicarse como tal a una caché.
- [StaffPurchasesRepository](lib/features/purchases/data/repositories/staff_purchases_repository.dart)
  conecta el núcleo desde Dart: revalida módulo y membresía, fija el token y
  exige la misma sesión y generación. Antes de enviar persiste UUID y payload
  inmutables mediante
  [StaffPurchaseOutbox](lib/features/purchases/data/repositories/staff_purchase_outbox.dart).
  Una respuesta perdida o una caída al guardar la confirmación conserva la
  solicitud para recuperar exactamente la misma operación; no genera otra compra.
- La migración SQLite **51** agrega únicamente `staff_purchase_operations` y
  un índice que permite una compra incierta por cuenta y billar. Conserva las
  operaciones confirmadas con su comprobante, sin sobrescribir las tablas de
  compras, productos, ventas o colas del propietario. La migración desde 50
  preservó datos anteriores y pendientes de venta en la prueba aislada; también
  pasaron las migraciones previas de promociones y caché de venta.
- El cliente valida actor, billar, UUID, cabecera, total, detalles, conversiones
  y revisiones del comprobante antes de confirmarlo localmente. Una respuesta
  nula, malformada o incoherente no libera el pendiente. Sin conexión para
  revalidar permisos no inicia ni recupera compras con un fallback de éxito.
  Tampoco descarta automáticamente pendientes por rechazos: falta integrar su
  resolución segura antes de habilitar el módulo completo.
- Validación final: **56 pruebas Flutter en 24 archivos** y **siete pruebas
  PostgreSQL aisladas** aprobadas. Cubren recuperación tras reabrir SQLite,
  persistencia previa al envío, confirmación local fallida, respuestas inválidas,
  sesión cambiada, revocación, conversión de presentaciones, costos, aislamiento,
  permisos cerrados, auditoría y rollback. Una prueba SQL simula la aparición
  tardía de un producto. No sustituyen pruebas concurrentes entre dispositivos
  ni las políticas reales: Flutter simula HTTP y SQL solo se ejecuta en PGlite.
- Análisis de ocho archivos Dart limpio; APK Android debug compilado **sin
  instalarlo**. Permanecen los avisos previos de Gradle/AGP/Kotlin. No se
  modificaron el proyecto Supabase, cuentas, buckets ni instalaciones.
- **Siguiente paso:** lectura de catálogo de compras con padre/piezas y costos
  explícitos, proveedores e historial; cliente persistente de gestión de
  proveedores; pantalla de personal para registrar, recuperar y consultar, sin
  cancelaciones, con tratamiento seguro de rechazos y pruebas de rutas/permisos.
  No montar `PurchasesPage` del propietario ni su sincronizador como atajo.

### Solicitudes adicionales y decisiones aprobadas (16/11/26)

Estos requisitos se incorporan a la cola previa al uso normal de roles. No
representan funcionalidades financieras desplegadas ni permisos habilitados.

1. **Jugador:** verificar el detalle propio con las mismas estadísticas que
   consulta el administrador; el portal ya enlaza `PlayerDetailPage` en modo
   lectura. Completar retas/training y opciones de victoria ya disponibles en
   registro de partidas. Las retas suman estadísticas competitivas; training no.
   El repositorio actual de enfrentamientos todavía suma ambos jugadores sin
   distinguir el tipo. No reclasificar partidas históricas por suposición.
2. **Caja y turnos:** se aprobó separar la operación de `Informes → Caja`,
   que quedará solo para consulta. El permiso de operar caja será independiente
   del de informes. Aperturas/cierres, retiros, gastos, conceptos y tickets
   pertenecen al apartado operativo, con actor, billar y turno identificables.
   - Efectivo físico esperado = fondo inicial + cobros/entradas en efectivo
     de esa caja - pagos/retiros en efectivo de esa caja.
   - Tarjeta y transferencia no modifican el cajón. Se desglosan por medio y
     participan en el flujo total de cobros/pagos, que no equivale a utilidad.
   - Una factura a crédito genera deuda; no representa pago ni salida hasta
     su liquidación. No restar dos veces la compra y el pago relacionado.
   - El cierre debe pedir efectivo contado y mostrar diferencia, con opción
     explícita de cerrar y abrir nuevo turno indicando su fondo inicial.
     No cerrar silenciosamente el anterior al abrir otro. Los tickets de
     movimientos y pagos deben poder reimprimirse sin repetir la operación.
   - **Correcciones pendientes detectadas:** el resumen actual suma ventas
     de todos los medios como efectivo; los auxiliares amplían el rango del
     turno a días completos; el esperado guardado al cierre omite el fondo
     inicial, aunque la pantalla sí lo incluye. Abrir turno cierra el anterior
     automáticamente. Corregir y probar juntos antes de habilitar caja.
3. **Mesas, completado localmente:** Configuración muestra listas separadas
   de juego y comanda mediante `ConfigTablesList`, conservando tipos, IDs,
   orden relativo y acciones de editar/eliminar. Los tipos existentes distintos
   de `Comanda` siguen siendo mesas de juego, incluido el tipo por defecto
   `Billar`. Cada grupo vacío se indica sin ocultar el otro. No se migraron
   datos ni se crearon tipos nuevos.
4. **Cierre de compra:** seleccionar efectivo, tarjeta, transferencia o
   crédito al confirmar, sin confundir medio de pago con origen del efectivo.
   Se aprobó **crédito total en esta etapa**; anticipos y abonos quedan en
   cola para cuentas por pagar. No basta agregar crédito al enum `CashSource`.
5. **Proveedor:** agregar días de crédito y preferencia de pago. Precargar
   las condiciones al confirmar una compra y permitir una excepción solo para
   esa compra, guardando su snapshot y vencimiento sin alterar defaults ni
   compras anteriores. Preparar migraciones SQLite/Supabase y relaciones por
   billar para saldo y futuros pagos auditados/idempotentes.

Los puntos 4 y 5 son **prerrequisitos de la nueva pantalla de Compras de
personal**. Ajustar contratos, modelos, validación de comprobantes y pruebas
antes de conectarla; conservar UUID/payload de operaciones inciertas y datos
históricos. No inventar pagos ni vencimientos históricos durante la migración.
El resto continúa en cola sin despliegue coordinado ni instalación todavía.

Validación de la separación de mesas:

- Tres pruebas de widget cubren listas mixtas, orden relativo, acciones con
  IDs/nombres originales, grupos vacíos y ausencia total de mesas.
- Junto con `config_session_guard_test.dart`, **cuatro pruebas aprobadas**.
  Formato verificado y análisis de los tres archivos Dart implicados limpio.
- La ejecución adicional de `table_business_migration_test.dart` falló:
  su fixture SQLite versión 43 crea solo `billiard_tables` y la actualización
  actual intenta alterar `sale_details`, ausente en ese fixture. Queda
  pendiente revisar esa prueba de migración antes de la validación coordinada;
  no se modificaron el esquema ni las migraciones para la separación visual.

### Migración corregida y adaptación de proveedores/crédito (16/11/26)

- **Resuelto el fallo de migración de mesas:** el fixture versión 43 omitía
  `sale_details`, existente en esa versión. La migración 48 necesita añadirle
  `cost_available`; no correspondía saltarla ni ocultar el error en producción.
  La prueba ahora conserva también una venta con su costo, además de la mesa
  ocupada, su índice y el aislamiento por billar. Se completaron las tablas
  mínimas de los otros fixtures afectados por las migraciones posteriores.
- **SQLite actual: 52.** Añade `credit_days` y `preferred_payment_method` al
  proveedor, y condición, medio, días, vencimiento, importe pagado y saldo a
  compras. Las columnas nuevas de datos anteriores quedan `NULL`: no se
  inventan pagos, deudas ni condiciones. Se probaron conservación de
  proveedores archivados, compras y payloads pendientes sin cambiar sus UUID.
- El formulario de proveedor permite días enteros no negativos y preferencia
  efectivo/tarjeta/transferencia/crédito; ambos datos pueden estar sin definir.
  Cero días significa vencimiento el mismo día, no ausencia de información.
  Las preferencias no registran pagos ni modifican compras anteriores.
- El guardado del proveedor conserva estos campos en su cola offline. La
  descarga valida sus valores y diferencia un campo omitido por un servidor
  antiguo de un `NULL` explícito: lo primero no borra el valor local y lo
  segundo sí permite limpiarlo. Un proveedor con escrituras locales pendientes
  sigue protegido de sobrescrituras por la descarga.
- Nuevo borrador
  [provider_credit_terms_partial.sql](supabase/provider_credit_terms_partial.sql).
  Debe preceder al cliente nuevo y a la RPC de proveedores. Esta RPC admite
  el contrato anterior de ocho campos o el nuevo de diez; una edición antigua
  conserva las condiciones actuales, mientras el contrato nuevo permite
  cambiarlas o limpiarlas explícitamente. No reescribe solicitudes, resultados
  ni auditorías guardadas y mantiene ejecución revocada.
- Nuevo borrador
  [purchase_payment_terms_partial.sql](supabase/purchase_payment_terms_partial.sql):
  añade `payment_condition`, `payment_method`, `credit_days`, `due_date`,
  `paid_amount` y `balance_due` a Supabase, con validación de coherencia.
  `cash_source` puede ser nulo para crédito. Son bases para cuentas por pagar;
  **no hay todavía operaciones de abonos, anticipos ni una cuenta por pagar
  operable**. Los registros históricos no reciben un backfill financiero.
- **Núcleo de Compras de personal adaptado:** las nuevas intenciones pueden
  incluir condiciones explícitas. Efectivo conserva origen caja/cajero;
  tarjeta y transferencia no afectan el cajón. Crédito exige proveedor y
  días, registra pagado **exactamente cero**, saldo igual al total y fecha de
  vencimiento a partir del día de registro UTC del servidor. Solo se admiten
  fechas representables hasta el año 9999.
- La elección de esa compra queda en su comprobante y auditoría, dentro de
  la misma transacción de stock/costos/detalles/movimientos. Una excepción de
  días no cambia al proveedor. Cambiar después sus preferencias no altera la
  compra ni el resultado de repetir su UUID. No se genera un retiro ni pago
  por registrar una factura a crédito.
- La RPC mantiene la firma original de seis argumentos como entrada compatible
  y añade una firma de siete con condiciones explícitas; **ambas siguen sin
  ejecución para `PUBLIC`, `anon` y `authenticated`**. Los payloads antiguos
  permanecen con sus cuatro parámetros, sin inyectarles nuevos valores.
  El outbox restaura ambos formatos y valida saldo, pagado y vencimiento antes
  de confirmar localmente. Una respuesta incoherente conserva el pendiente.
- **Compatibilidad con el propietario:** al descargar una compra a crédito
  se conservan sus condiciones y saldo en SQLite y no se transforma el origen
  nulo en `caja`. El detalle y su PDF muestran crédito, vencimiento y saldo;
  el historial usa un indicador de crédito. Una prueba descarga una factura
  de 250 y verifica que el resumen de efectivo queda exactamente igual.
  Esto no corrige todavía los demás problemas de turnos/caja listados arriba.
- El diagnóstico de despliegue informa las ocho columnas nuevas de
  proveedores/compras y ambas firmas de la RPC, sin consultar datos personales
  ni modificar filas.
- Validación final: **26 pruebas Flutter en 13 archivos**, **cinco pruebas
  PostgreSQL/PGlite**, análisis de **17 archivos Dart** limpio y APK debug
  compilado **sin instalar**. Incluye crédito recuperado después de reabrir
  SQLite, respuesta perdida, rechazo de abonos incluso diminutos, vencimientos
  alterados, contratos antiguos, aislamiento, auditoría y permisos cerrados.
  Se mantienen los avisos previos de Gradle/AGP/Kotlin.
- **Continuación:** la confirmación de pago y sincronización del propietario
  se completaron localmente en la sección siguiente. Siguen pendientes
  catálogo, proveedores, historial y pantalla de personal con recuperación y
  resolución segura de rechazos. Compras de personal sigue bloqueado.

No se ejecutaron estos borradores en Supabase ni se habilitaron roles, Edge
o instalaciones. Se conserva el despliegue coordinado como requisito.

### Confirmación de pagos conectada en Compras (16/11/26)

- El registro del **propietario** ya solicita el pago al confirmar, no al
  preparar el carrito. Precarga la preferencia del proveedor y sus días de
  crédito, y permite cambiarlos solo para esa compra. Cancelar conserva el
  carrito; confirmar no modifica al proveedor.
- Ofrece efectivo, tarjeta, transferencia y crédito. Solo efectivo solicita
  origen caja/cajero. Crédito requiere proveedor y plazo explícito: pagado
  cero, saldo total y vencimiento desde el día UTC de registro. No genera
  salida de caja ni admite anticipos. Se rechazan plazos cuyo vencimiento
  exceda el año 9999 antes de construir una duración que pueda desbordarse.
- Compra, detalles, stock, costos y movimientos de inventario se guardan en
  una sola transacción SQLite. Un fallo de movimiento revierte todo; un cambio
  de sesión durante la confirmación rechaza el registro. Las sincronizaciones
  de stock posteriores también comprueban la sesión original.
- El carrito se limpia después del guardado y antes de imprimir. Si falla el
  comprobante, se informa que la compra ya quedó guardada y puede reimprimirse
  desde el historial, evitando un segundo registro por reintentar la impresión.
  Detalle/PDF incluyen las condiciones financieras.
- El outbox conserva UUID y payload frente a respuesta perdida, reapertura o
  cambio local posterior. Los pendientes antiguos no reciben campos nuevos.
  Las compras nuevas con condiciones usan **`sync_owner_purchase_with_payment`**;
  las antiguas conservan `sync_owner_purchase`. Si falta la entrada nueva en
  el servidor, la compra permanece pendiente: **no se usa una RPC antigua que
  pudiera confirmar ignorando el crédito**.
- La RPC valida pago/saldo, proveedor, detalles, total y vencimiento. No permite
  modificar las condiciones ya registradas, borrarlas mediante un cliente
  antiguo ni inventarlas para compras históricas. La anulación conserva el
  snapshot; para futuras cuentas por pagar deben excluirse compras anuladas.
  Fechas con distinto formato pero el mismo instante son compatibles.
- El diagnóstico de sincronización del propietario informa la presencia de
  las tres entradas RPC. Las columnas de proveedores/compras deben prepararse
  antes de las RPC adaptadas y del cliente. Los propietarios deben actualizar
  sus clientes antes de modificar compras con condiciones nuevas.
- **Validado localmente:** 20 pruebas Flutter en seis archivos, cinco pruebas
  PostgreSQL/PGlite, análisis limpio de diez archivos Dart y APK debug compilado
  sin instalar. Incluye excepción por compra sin cambiar al proveedor, crédito
  sin alterar efectivo, reversión transaccional, sesión cambiada, servidor sin
  RPC nueva, reintento con el mismo UUID, anulación y reaplicación del SQL
  conservando datos. Persisten los avisos previos de Gradle/AGP/Kotlin.
- **Roles todavía no habilitados.** El siguiente bloqueo de Compras es la
  pantalla de personal, con catálogo/proveedores/historial autorizados, cliente
  persistente de proveedores y resolución segura de rechazos. Después deben
  cerrarse los módulos autorizables restantes y validarse el despliegue
  coordinado SQL/RLS/Edge y cliente, con aislamiento, revocación y coexistencia
  con propietarios offline, antes de abrir los gates.

No se ejecutó SQL remoto, no se desplegó Edge, no se instalaron aplicaciones
y no se activaron permisos ni flags de personal.

### Pantalla de Compras de personal y preparación del piloto (16/11/26)

- Se preparó `StaffPurchasesPage`, **deshabilitada por defecto y todavía sin
  conectar al portal**. Permite buscar productos, capturar cantidad y costo
  por presentación, elegir proveedor, confirmar el pago y consultar el resumen
  de las últimas 50 compras. No ofrece cancelaciones ni edición de proveedores.
- El catálogo online incluye costo, producto base y piezas por presentación;
  excluye promociones e inactivos. Un costo desconocido sigue siendo desconocido:
  no se transforma en cero. Se rechazan presentaciones sin base activa.
  Proveedores conservan sus datos completos, plazo y preferencia de pago.
- Las lecturas filtran billar y usan el token de la sesión capturada. Se recorren
  páginas cortas por clave, comprobando orden, duplicados y ámbito, y se verifica
  nuevamente el permiso de Compras antes de entregar resultados. Los datos no
  se escriben en las tablas locales del propietario.
- El historial distingue condiciones históricas sin completar de crédito y
  contado. Valida saldo, pagado y vencimiento, sin inferir pagos antiguos. Para
  una compra anulada se muestra el saldo histórico, no una deuda exigible.
- La confirmación reutiliza el diálogo de pagos y las preferencias del proveedor.
  Los ítems y condiciones se congelan antes de enviar. Tras una respuesta incierta,
  se bloquea una nueva compra y se ofrece recuperar la misma solicitud persistida:
  no se borra, modifica ni sustituye su UUID automáticamente.
- **Para terminar Compras de personal** faltan el cliente persistente de edición
  auditada de proveedores, la resolución segura de rechazos definitivos y la
  conexión al portal con sus pruebas de rutas/permisos. La pantalla preparada
  no implica que estos pendientes estén resueltos ni habilita roles.
- Se añadió
  [private_image_rollout_diagnostic.sql](supabase/private_image_rollout_diagnostic.sql),
  **de solo lectura**. Devuelve únicamente conteos: buckets presentes/públicos,
  imágenes y marcadores, objetos sin billar conocido, referencias fuera del
  billar de su fila y rutas no resueltas. No devuelve URLs ni datos personales,
  no mueve objetos y no cambia políticas o privacidad.
- Este diagnóstico no verifica el host ni decodifica URLs, y no sustituye pruebas
  contra la API. Referencias externas, no canónicas o codificadas requieren revisión;
  ningún resultado se presenta como autorización automática de privatización.
- **Pruebas reales por etapas:** se puede comenzar ahora por el preflight de
  solo lectura y las imágenes del propietario con un cliente compatible.
  Después se prueban cargas/lecturas autenticadas, tickets, caché offline y
  denegación sin sesión o desde otro billar. Con esos resultados se revisa y
  autoriza el cambio de los tres buckets, independientemente de los módulos
  de negocio que sigan pendientes.
- Un piloto posterior de personal debe limitarse a módulos expresamente
  preparados y desplegados en conjunto con Auth/Edge/RPC/RLS; los demás deben
  permanecer bloqueados. No hace falta terminar todas las mejoras de jugadores
  y caja para empezar ese piloto, pero no equivale a habilitar uso diario libre.
- **Validación local:** 27 pruebas Flutter en seis archivos, cuatro pruebas
  PostgreSQL/PGlite, análisis limpio de cuatro archivos Dart y APK debug
  compilado sin instalar. Incluye interacción real del widget para crédito,
  bloqueo de nueva intención y recuperación del mismo payload; se mantienen
  pruebas de persistencia, aislamiento, revocación y caché privada sin fallback
  después de una denegación. El diagnóstico detectó rutas ajenas y no resueltas
  sin cambiar buckets en la base aislada.

No se ejecutaron pruebas contra Supabase real en esta etapa. Los buckets no se
modificaron, no hubo instalaciones y los flags de personal permanecen cerrados.

### Preflight real de Storage recibido (16/11/26)

- El usuario ejecutó el diagnóstico de solo lectura en el proyecto actual.
  Los tres buckets existen y continúan públicos.
- `product_images`: una imagen y dos marcadores; `player_avatars`: cero
  imágenes y dos marcadores; `promo_images`: sin imágenes ni marcadores.
  No se detectaron objetos de imagen sin billar conocido.
- Solo se reportó una referencia, del logo: ruta resuelta, dentro del billar
  de su fila y canónica según el diagnóstico. No se detectaron referencias
  externas/no canónicas ni rutas pendientes en los campos examinados.
- Los cuatro marcadores de carpeta no son imágenes y no requieren borrarse.
  Este resultado no justifica mover, borrar ni recrear objetos.
- Queda despejada la revisión estructural de las referencias reportadas.
  **No se ha comprobado aún el acceso por la API real ni la compatibilidad de
  la instalación utilizada para las siguientes pruebas.** El resultado no
  valida por sí solo privacidad, aislamiento o funcionamiento offline.
- Siguiente paso: prueba controlada con el cliente del propietario y el logo
  existente, incluyendo solicitud autenticada, vista previa/reimpresión de
  un comprobante existente y reapertura offline sin borrar datos ni crear
  ventas. Después se coordina el cambio de privacidad y se comprueban accesos
  permitidos/denegados; no se presenta una URL pública funcionando como prueba
  de aislamiento.
- No hace falta esperar las mejoras de jugadores, caja o el cierre de Compras
  para continuar esta validación de Storage. No se autorizaron ni ejecutaron
  cambios de buckets con este resultado.

### Primera descarga real autenticada en Android (16/11/26)

- El usuario eligió Android y autorizó actualizar M2004J19C, confirmando la app
  cerrada y sin operaciones en curso. Se utilizó exclusivamente `adb install -r`;
  no hubo desinstalación ni comandos de borrado de datos.
- El SHA-256 del APK instalado coincide con el APK validado localmente. La app
  abrió correctamente. No se operó en A60L ni en otros dispositivos.
- Se añadió una señal solo de depuración después de un HTTP 200 de la descarga
  autenticada: bucket y cantidad de bytes, sin URL, ruta, usuario ni token.
  La lectura de logs se limitó a esa señal del proceso de esta app.
- **Confirmación real:** `product_images`, HTTP 200 autenticado, **3.061.938 bytes**.
  Corresponde al único objeto de imagen reportado por el preflight, el logo.
  No se presenta una copia de caché como prueba de descarga remota.
- La señal se validó con dos pruebas Flutter dirigidas, análisis limpio del
  servicio y nueva compilación de APK antes de instalar.
- Pendientes: confirmación visual del logo, vista previa/reimpresión de un
  comprobante existente y reapertura offline sin borrar datos ni crear ventas.
  No se modificaron buckets ni roles. La descarga autorizada en un bucket
  todavía público no demuestra por sí sola el aislamiento tras privatizarlo.

- Resultado manual del usuario: **logo visible con internet** y **reapertura
  sin Wi-Fi/datos conservando el logo**. No hay comprobantes disponibles; la
  prueba visual de ticket no se realizó y no se contará como aprobada.
  Los accesos existentes a vista previa de ticket requieren una venta previa;
  no se registrará una venta ficticia solo para completar esta comprobación.
- El siguiente hito es autorizar y coordinar el cambio de privacidad, verificar
  nuevamente el acceso autenticado del propietario y el rechazo de la URL
  pública sin sesión. La prueba visual del ticket queda señalada para cuando
  exista un comprobante o una vista previa independiente segura.
- El usuario autorizó expresamente pasar al cambio de privacidad de los tres
  buckets. La autorización se limita a
  [private_image_storage_partial.sql](supabase/private_image_storage_partial.sql),
  ejecutado completo y de forma coordinada; no habilita otros borradores,
  creación de personal ni flags de roles.
- Se añadieron límites locales de bloqueo de tres segundos y ejecución de
  treinta segundos a su transacción; se volvió a aprobar la prueba aislada de
  políticas. **La aplicación remota sigue pendiente de ejecución y confirmación
  por el usuario**; no se marcarán buckets privados antes de recibir el resultado.
- La verificación posterior enviada por el usuario todavía devuelve
  `public = true` para los tres buckets. El usuario aclaró que recibió la
  consulta de verificación, pero necesita el script completo pegado en el chat,
  no solo el enlace al archivo. El cambio sigue sin aplicarse; se entrega el
  contenido completo antes de continuar con las pruebas de acceso privado.

### Privacidad de buckets confirmada por consulta remota (16/11/26)

- Tras entregar el script completo, el usuario reportó `public = false` para
  `player_avatars`, `product_images` y `promo_images`. Queda confirmado el
  indicador de privacidad de los tres buckets, no todavía el aislamiento por API.
- Continúan pendientes la descarga autenticada del propietario después del
  cambio, el rechazo de la URL pública sin sesión y la comprobación con otra
  cuenta autorizada de prueba. Las pruebas online/offline anteriores al cambio
  no se contarán como validación posterior.
- No se habilitaron roles ni se desplegaron los otros scripts preparados.
  La prueba visual de ticket sigue pendiente por no haber comprobantes.
- Después del cambio, el usuario reabrió la app con internet en M2004J19C y
  confirmó el logo visible. La lectura limitada al proceso actual y a eventos
  posteriores al inicio de esta comprobación registró nuevas descargas
  autenticadas HTTP 200 de `product_images`, de **3.061.938 bytes** cada una.
  Queda validado el acceso real del propietario después de privatizar, no solo
  la caché. Siguen pendientes la denegación anónima y el aislamiento entre cuentas.
- Se probó la antigua URL pública del logo existente mediante GET sin
  `Authorization`, sin seguir redirecciones y evitando caché con un parámetro
  de prueba. Se descartó el cuerpo en la primera solicitud; una segunda lectura
  acotada confirmó **HTTP 400**, con `statusCode: 404` y
  `error: Bucket not found` de Storage. No se descargó la imagen sin sesión.
  La URL real no se guarda en este documento.
- Queda validada la denegación anónima para el logo de `product_images`.
  No se presenta como prueba de acceso autenticado entre billares ni como
  descarga probada en los otros buckets, que no contienen imágenes actualmente.
  Faltan la reapertura offline posterior al cambio y la prueba entre cuentas
  cuando haya cuentas de prueba autorizadas.
- El usuario confirmó la reapertura **posterior al cambio**, sin Wi-Fi ni datos:
  la app abre y muestra el logo. Quedan aprobadas para el propietario la descarga
  autenticada y la continuidad offline, y para el logo la denegación anónima.
- El usuario no dispone de otra cuenta autorizada de un billar distinto.
  La prueba de aislamiento entre cuentas queda pendiente por ese motivo;
  no se crearon cuentas ni se abrió ningún rol para suplirla.
  Este límite no impide continuar la implementación local de los módulos
  pendientes, pero no permite declarar validado el aislamiento entre cuentas.

### Cliente persistente de proveedores de personal (16/11/26)

- Se integraron alta, edición y archivado de proveedores a la pantalla
  preparada de Compras de personal. Conserva `enableForIntegration = false`
  por defecto y todavía no está conectada al portal ni a las rutas de personal.
  No se modificaron los flags globales, cuentas, grants ni datos remotos.
- [StaffProviderDraft](lib/features/purchases/domain/entities/staff_provider_operation.dart)
  congela UUID, ID de proveedor, operación, diez campos y relaciones. Reutiliza
  `ProviderEntity` para las condiciones de pago y el patrón de ID del
  propietario; restaurar/reintentar nunca genera un ID nuevo.
- SQLite pasa a **53**: añade exclusivamente `staff_provider_operations`,
  separada de las colas del propietario y de compras, con una sola solicitud
  pendiente por actor y billar. El comprobante se conserva después del éxito.
  Las migraciones anteriores y la creación de bases nuevas siguen incluyendo
  sus tablas; no se reescriben compras ni payloads pendientes.
- [StaffProvidersRepository](lib/features/purchases/data/repositories/staff_providers_repository.dart)
  exige permiso online `purchases` antes y después de operar, fija el token
  capturado y comprueba la sesión. Persiste antes de llamar a la RPC auditada;
  no utiliza el repositorio ni la sincronización del propietario.
- La lectura de relaciones pagina por ID hasta una página vacía, incluso con
  páginas cortas, mediante el proveedor unido y filtrado por billar. Rechaza
  relaciones de otro proveedor/billar, repetidas o desordenadas. El formulario
  conserva las relaciones cuyos productos ya no aparecen en el catálogo;
  retirarlas requiere desmarcarlas explícitamente.
- El formulario permite editar los datos del proveedor, días de visita,
  productos, días de crédito y pago preferido. Días vacíos siguen sin definir;
  cero conserva su significado. No modifica compras históricas ni registra
  pagos. Archivar pide confirmación y no ofrece borrado físico.
- El comprobante se valida contra actor, billar, UUID, proveedor, operación,
  estado activo, campos financieros y relaciones solicitadas. Una RPC ausente,
  respuesta perdida/inválida, revocación o fallo al guardar el comprobante
  conserva la intención para recuperar la misma solicitud. Mientras haya un
  cambio de proveedor incierto, la pantalla bloquea nuevas operaciones.
- Validación final: **33 pruebas Flutter en seis archivos**, incluidas
  migración desde 52, reapertura de SQLite, respuesta perdida, fallo de commit,
  recibos inválidos, revocación/cambio de sesión, relaciones y formulario.
  La prueba de pantalla comprueba bloqueo y rehabilitación de los botones de
  proveedor tras recuperar, sin reenviar una intención nueva.
- Pasaron **dos pruebas PostgreSQL aisladas** de compras/proveedores auditados;
  análisis de ocho archivos Dart sin problemas y APK Android debug compilado
  **sin instalarse**. Persisten los avisos previos de Gradle/AGP/Kotlin; no se
  actualizaron dependencias.
- Siguiente paso: protocolo seguro de rechazos definitivos para liberar solo
  solicitudes que el servidor confirme que no se aplicaron; después, conectar
  Compras al portal/rutas y validar permisos antes del despliegue coordinado.
  Los pendientes inciertos todavía no tienen botón de descartar.

### Resolución definitiva y conexión de Compras al portal (16/11/26)

- Se preparó
  [staff_purchase_resolution_partial.sql](supabase/staff_purchase_resolution_partial.sql)
  con la RPC `resolve_staff_purchase_request`, para compras y operaciones de
  proveedores. Requiere las dos RPC y sus tablas de solicitudes anteriores;
  no se debe desplegar aisladamente ni antes de esas dependencias.
- Exige identidad confiable de personal, billar coincidente, membresía activa,
  contraseña cambiada y permiso `purchases`. Bloquea la membresía y utiliza la
  misma inserción idempotente y bloqueo de fila que la operación original.
  Un UUID de otro actor, billar o payload se rechaza sin devolver su resultado.
- Si la operación ya se aplicó, devuelve su comprobante original y no cancela
  compras ni revierte proveedores. Si no se aplicó, deja un resultado terminal
  `not_applied_closed` ligado a tipo, UUID, actor, billar y payload. Una petición
  original que llegue después devuelve ese cierre sin ejecutar cambios.
  No se confunde una consulta sin filas con la imposibilidad de recibir
  peticiones tardías.
- El cierre persiste en el ledger del servidor y en la columna `receipt` de la
  cola local; no se borra la solicitud ni se modifica su payload. SQLite sigue
  en **53**. Se validan identidad, tipo, motivo y contenido completo, incluidas
  condiciones financieras y detalles; el orden de claves JSON no altera la
  comparación del payload.
- La notificación de rechazo se emite después de confirmar la transacción
  SQLite. Si falla la red, falta la RPC, cambia/revoca la sesión, la respuesta
  es inválida o no se puede guardar el comprobante, el pendiente se conserva.
  Reenviar un UUID ya cerrado localmente no vuelve a llamar a la operación.
- En las tarjetas pendientes se añadió la verificación de cierre, separada de
  recuperar/reintentar. Antes de contactar al servidor explica y confirma
  ambos resultados posibles. Solo una respuesta terminal validada libera la
  pantalla para corregir y enviar una intención nueva; no hay borrado local
  arbitrario ni cancelación de compras aplicadas.
- [StaffRouteGate](lib/features/auth/presentation/pages/staff_route_gate.dart)
  conecta la tarjeta y ruta de Compras a la pantalla de personal. Exige
  `purchases`; `inventory` o `reports` no abren esa ruta. La tarjeta indica
  registro/proveedores sin cancelaciones. El router sigue enviando las cuentas
  de personal al gate, no a la pantalla del propietario.
- Se mantiene el opt-in de integración y el acceso normal de personal cerrado.
  No se cambiaron flags de gestión, cuentas, grants ni Edge, y no se ejecutó SQL
  remoto. El diagnóstico de despliegue ahora incluye la RPC de resolución.
- Validación: **35 pruebas Flutter en tres archivos**, con respuesta aplicada
  perdida, cierre perdido, recibos alterados, crédito, cambio/revocación de
  sesión, fallo de commit, reapertura de SQLite, no reenvío del UUID cerrado,
  confirmación/cancelación del diálogo y rehabilitación de acciones.
- El flujo completo simulado verifica login/cambio de contraseña, tarjeta de
  Compras, rechazo de ruta directa sin permiso, acceso con `purchases`,
  revocación al reanudar, retiro de datos y bloqueo por defecto. Los callbacks
  HTTP del test usan `expectSync` para no competir con el bombeo asíncrono de
  widgets mientras se abre SQLite.
- Pasaron **tres pruebas PostgreSQL aisladas**: cierre antes de una petición
  original tardía (legacy y financiera), recuperación después de aplicar,
  cierres repetidos, fallo original sin efectos, aislamiento por actor/billar,
  permisos y diagnóstico con ejecución aún revocada. Se validaron ambos órdenes
  secuenciales; no equivalen a una prueba concurrente de la API real de Supabase.
- Análisis de diez archivos Dart sin problemas y APK Android debug compilado
  **sin instalarse**. Persisten los avisos previos de Gradle/AGP/Kotlin.
- Los dos bloques solicitados quedan implementados y validados localmente.
  Sigue el diagnóstico remoto y el despliegue coordinado de esquema, RPC/RLS,
  Edge y cliente, con piloto autorizado por módulos. Las pruebas reales de
  cuentas de personal, aislamiento entre cuentas y concurrencia siguen
  pendientes; no se declara habilitación de roles en producción.

### Diagnóstico remoto y lote agrupado de preparación de personal (16/11/26)

- Diagnóstico recibido: los seis campos de membresía están instalados, con
  índice de usuario y restricciones validadas. No hay cuentas de personal ni
  incompatibilidades de datos. Faltan las nueve tablas de solicitudes/auditoría,
  las funciones de personal y las ocho columnas financieras de compras/proveedores.
- `SELECT` concedido a `anon` sobre membresías no demuestra exposición: sigue
  instalada la política restrictiva `owner_no_anon` con ambas condiciones falsas.
  Los tres buckets ya fueron confirmados privados; no se vuelve a pedir esa prueba.
- Se generó `supabase/staff_rollout_install.sql`, archivo completo para ejecutar
  en SQL Editor. Agrupa doce fuentes en **una transacción**, sin sus `BEGIN`/
  `COMMIT` individuales. Se reproduce con
  `node supabase\build_staff_rollout.cjs`; la prueba comprueba que el SQL entregado
  coincide con las fuentes. No ejecutar los borradores por separado.
- Antes de modificar el esquema, bloquea cambios concurrentes de membresías y
  exige cero cuentas de personal, campos previos, guardas base RLS/anon y los tres
  buckets privados. Si falta un prerrequisito se detiene, sin inventar datos.
- Instala primero condiciones financieras y actualiza la RPC financiera del
  propietario, preservando la firma legacy. Después instala cuentas, guardas,
  ventas, proveedores, compras y resolución definitiva. No vuelve a aplicar el
  aislamiento owner sobre las nuevas políticas de personal.
- Al final revoca y verifica el acceso `anon`/`authenticated` a **todas las
  firmas** de los endpoints de personal. Mantiene los permisos de los helpers
  usados por RLS y las concesiones de servicio necesarias para Edge. No crea
  cuentas ni activa flags, y no instala ninguna APK.
- Conserva las políticas existentes de Storage y los buckets privados; el
  guard de módulos añade únicamente restricciones de escritura de avatares.
  El diagnóstico de salida se ejecuta después del `COMMIT`: un error anterior
  revierte la instalación; ante cualquier error detenerse, ejecutar `ROLLBACK;`
  y revisar el mensaje antes de continuar.
- Validación: once pruebas PostgreSQL/PGlite relacionadas aprobadas, incluida
  la instalación agrupada dos veces, rollback de un fallo inyectado antes del
  commit, conservación de datos y políticas previas, lectura/escritura del
  propietario, aislamiento de otro billar, crédito idempotente, denegación
  anónima y bloqueo de RPC de personal. No equivalen a pruebas remotas reales.
- **El usuario ejecutó el lote y entregó el diagnóstico remoto satisfactorio.**
  Están instaladas las nueve tablas nuevas con RLS, todas las funciones y las
  ocho columnas financieras. Continúa sin cuentas de personal y con todos sus
  endpoints cerrados a `authenticated`. Jugadores/caja permanecen en cola.

### Piloto de tres módulos preparado después de instalar la base (16/11/26)

- El resultado real mostró `EXECUTE anon` en dos helpers por las concesiones
  predeterminadas de Supabase. Se corrigieron los dos scripts para revocar
  explícitamente `PUBLIC`, `anon` y `authenticated`, devolviendo el permiso
  necesario a `authenticated`. El archivo agrupado se regeneró; **no hace falta
  repetir la instalación remota**, porque la activación corrige los helpers ya
  instalados. No se detectó acceso anónimo a filas a partir de ese diagnóstico.
- `staff_pilot_activation.sql` abre solo catálogo/venta/conciliación,
  compras/proveedores/resolución y consulta administrativa de personal.
  Creación, finalización, contraseña y actualización de cuentas continúan
  restringidas al servicio. Conserva RLS y Storage privado y rechaza cuentas
  asignadas a módulos ajenos al piloto. Ejecutarlo solo después de desplegar Edge.
- Edge queda habilitable con el secreto `STAFF_PILOT_ENABLED=true`, deshabilitado
  por omisión. Tanto altas como cambios rechazan módulos distintos de
  `quick_sale`, `inventory`, `purchases`; el formulario ofrece solo esos tres.
  El contrato general de módulos se conserva para no reinterpretar datos.
- El cliente se activa únicamente al compilar con
  `--dart-define=STAFF_PILOT_ENABLED=true`. El router normal entrega el opt-in
  a login, inicio y portal, y Configuración habilita la gestión. Las
  compilaciones normales y las llamadas de integración sin opt-in siguen
  bloqueadas por defecto.
- Validación: 24 pruebas Node/PGlite relacionadas aprobadas, incluida activación
  repetida, cuentas fuera del piloto y concesiones predeterminadas como las
  remotas. Cinco pruebas Flutter estándar aprobadas; además pasó el flujo
  completo compilado con el flag del piloto y usando el router de entrada real.
  Análisis de seis archivos Dart sin problemas y `deno check` del entrypoint
  Edge aprobado mediante npm, sin ejecutar ni desplegar la función.
- APK debug del piloto compilado correctamente, **sin instalarse**. Persisten
  los avisos previos de Gradle/AGP/Kotlin. No se ejecutaron conexiones remotas
  adicionales ni se buscaron credenciales.
- Pendiente externo: configurar el HMAC del servidor sin compartirlo y sin
  rotarlo si existe, desplegar `player-admin` completo, confirmar el despliegue,
  ejecutar la activación SQL y autorizar actualización sin borrar datos.
  La CLI disponible se verificó con `functions deploy --help`: usa
  `--remote=<project-ref> --use-api`, sin Docker ni vinculación a PostgreSQL.

### Activación remota y actualización Android realizadas (16/11/26)

- El usuario inició sesión en la CLI y confirmó el despliegue de `player-admin`.
  **La CLI quedó operativa con esa nueva sesión**: ya no aplica el bloqueo
  anterior de conexión para estos pasos. No se buscaron credenciales ni se
  volvieron a intentar conexiones directas con contraseña de PostgreSQL.
- Se confirmó que el HMAC ya existía y se conservó, sin imprimir ni guardar su
  valor. Se creó únicamente `STAFF_PILOT_ENABLED=true`; la API confirmó el cambio.
  No volcar listados de secretos: la CLI actual incluye un campo `value`.
- Se ejecutó remotamente `staff_pilot_activation.sql` mediante
  `npx supabase db query --remote=<ref> --file <archivo> --yes`.
  Usar `--file` en Windows: el intento de SQL multilínea como argumento llegó
  vacío y recibió HTTP 400, sin aplicar cambios. El archivo sí se ejecutó.
- Una consulta independiente de solo lectura verificó la persistencia:
  **17 firmas presentes, cero endpoints anónimos, seis endpoints de cuentas
  solo al servicio**, permisos de cliente previstos, tablas con RLS y columnas
  financieras instaladas. Continúa sin cuentas de personal creadas.
- Después de configurar el flag se redesplegaron desde este repositorio los
  seis archivos exactos de Edge previamente validados. La CLI confirmó éxito.
- El usuario autorizó explícitamente actualizar M2004J19C sin borrar datos.
  `adb install -r` devolvió **Success** y se abrió la actividad principal.
  Android confirmó versión 2.0.0 y actualización realizada; el proceso continúa
  ejecutándose. No se desinstaló, no se borraron datos y no se tocó otro teléfono.
- El filtro de señales de inicio no devolvió confirmación `App services ready`
  ni un fallo de inicialización. No se considera eso una prueba de interfaz ni
  de migración real completa. Falta que el usuario abra **Configuración >
  Personal** y confirme `AGREGAR USUARIO` o comunique el mensaje mostrado.
- Ya no se necesita que el usuario busque `project_ref`, configure el flag ni
  copie SQL. Sigue el primer acceso real de administrador/personal, cambio
  obligatorio de contraseña y pruebas autorizadas de los tres módulos,
  revocación y aislamiento. No crear cuentas ni operaciones ficticias por rutina.

### Diagnóstico del botón ausente al volver a ejecutar desde VS Code

- El usuario vio Personal sin botón de alta. Se inspeccionó exclusivamente la
  app M2004J19C del workspace actual mediante Dart SDK/VM Service.
  Configuración y `StaffManagementSection` estaban construidas; la evaluación
  directa confirmó **`staffPilotEnabled=false` y
  `_staffManagementEnabled=false`** en la ejecución real.
- Había una nueva sesión de depuración y el APK local se había recompilado
  después de la actualización autorizada: el arranque de F5 no enviaba el flag.
  No era evidencia de un fallo de permisos de Supabase.
- Se añadió `--dart-define=STAFF_PILOT_ENABLED=true` al perfil existente
  **App Integral (Supabase)** en `.vscode/launch.json`, conservando su carga de
  configuración y el perfil stub. No se leyeron los valores de `.env`.
- El usuario detuvo la ejecución y arrancó de nuevo con ese perfil en
  M2004J19C; confirmó **«Aparece AGREGAR USUARIO y carga sin errores»**.
  Queda validado el acceso administrativo real a Personal. Hot reload/restart
  no cambia los argumentos de compilación de la sesión.
- No hace falta más SQL ni cambiar secretos para comenzar el piloto.
  Sigue crear desde la app una cuenta autorizada, entregar su contraseña
  temporal fuera del chat y comprobar cambio obligatorio, módulos, revocación
  y operaciones reales autorizadas. No se creó ninguna cuenta de prueba.

### Depuración simultánea de los dos teléfonos

- Se añadieron perfiles con destino explícito para **Personal - M2004J19C**
  y **Administrador - A60L**, y el compuesto **Ambos telefonos (piloto)**.
  Ambos conservan la configuración Supabase y el flag del piloto.
- Con autorización del usuario se detuvo la sesión anterior y se inició el
  compuesto desde VS Code, sin desinstalar ni borrar datos o cambiar cuentas.
  Los nombres de los perfiles no seleccionan automáticamente el rol del usuario.
- VS Code mostró **dos sesiones activas**. DTD confirmó ambas conexiones;
  cada VM respondió por separado, con Android arm64 en M2004J19C y Android
  arm en A60L. Los dos isolates principales estaban ejecutándose
  (`pauseEvent.kind=Resume`), sin errores de ejecución registrados al consultar.
  Esto verifica el arranque dual, no las operaciones reales de cada módulo.
- Se validó el JSON, los dos destinos distintos y el flag en ambos perfiles.
  README explica cómo alternar los registros mediante **Sesión de depuración**.
  Detener una sesión del compuesto detiene las dos; los perfiles individuales
  permiten iniciarlas por separado.
- Continúan pendientes la imagen del negocio en A60, simplificar la contraseña
  temporal y definir permisos efectivos por módulo/subcategoría. No se ampliaron
  permisos del piloto ni se realizaron operaciones ficticias para este arranque.

### Inicio de personal con identidad del negocio y cards originales

- Se reemplazó la lista del portal por un inicio con `HomeHeader`, `HomeLayout`
  y `ModuleCard`. Administrador y personal comparten el catálogo visual
  `home_modules.dart`; personal filtra por módulos asignados e integrados.
  Las rutas operativas siguen pasando por `StaffRouteGate` y sus verificaciones.
- El encabezado muestra el usuario validado de la membresía, no el nombre del
  perfil de VS Code ni una etiqueta administrativa. Incluye nombre del negocio,
  logo privado, color, búsqueda y categorías de las cards disponibles.
- Se añadió `staff_business_profile.sql`: devuelve exclusivamente billar,
  nombre, logo y color para una membresía de personal activa, del mismo billar
  y sin cambio de contraseña pendiente. No concede acceso directo a la tabla
  de configuración. Fallos o respuestas de otro billar bloquean el inicio con
  un error y opción de reintentar, sin reutilizar identidad de otra cuenta.
- Con autorización expresa se aplicó solamente esta actualización incremental
  al proyecto remoto y se recargó la app de personal. Una consulta independiente
  confirmó la función instalada, ejecución autenticada y **sin ejecución anon**.
  La instalación agrupada, activación y diagnóstico incluyen la nueva función
  para proyectos nuevos; no se reaplicó la instalación agrupada al piloto.
- En el teléfono de personal se verificó la membresía real con los tres módulos
  del piloto, identidad cargada y ausencia de error en el guard. El cargador
  privado del logo completó su descarga con **3 061 938 bytes**. No se imprimieron
  tokens ni URLs privadas. La app del A60 no fue reiniciada ni se da por resuelto
  su reporte anterior de imagen.
- Validación: seis pruebas Flutter aprobadas (flujo de acceso y cards, usuario
  visible, respuesta de otro billar, actualización de permisos, logo de dueño
  e imágenes privadas); tres pruebas PostgreSQL/PGlite aprobadas para lectura
  limitada, instalación y diagnóstico. Análisis Dart de los ocho archivos
  involucrados sin incidencias. No se realizaron ventas ni compras de prueba.

### Confirmación posterior: logo del A60L (16/11/2026, 22:02)

- El usuario confirmó que la imagen del negocio ya cargó en A60L. Esto
  sustituye las notas anteriores que dejaban pendiente ese reporte.
- No hubo una corrección adicional ni una medición de tiempos en este cierre;
  la causa de la demora sigue sin determinarse. No dar por demostrado un bug
  ni lentitud del dispositivo. Reabrir el diagnóstico solo si se reproduce.
- El siguiente trabajo es simplificar la contraseña temporal y después definir
  permisos por módulo/subcategoría; no volver a investigar el logo por rutina.

### Contraseña temporal simplificada (17/11/2026)

- Implementada y desplegada en `player-admin`: nuevas altas con 14 caracteres
  legibles, las cuatro clases de caracteres y sin prefijo fijo. HMAC usa un
  dominio v2 separado; su clave y fingerprint permanecen intactos.
- Auth guarda la versión en `app_metadata`, no en metadatos editables por el
  personal. Al recuperar una solicitud, se valida el usuario, billar, tipo de
  cuenta y solicitud antes de derivar la contraseña según la versión guardada.
  Ausencia de versión significa legacy v1; versiones inválidas fallan explícitamente.
- La entrega solo consulta la contraseña si la finalización autoriza recuperarla.
  Una consulta temporalmente fallida devuelve 503 y permite repetir la misma
  solicitud sin recrear usuarios ni auditorías. No se resetea ninguna contraseña.
- Validación: **25 pruebas TypeScript aprobadas**, incluyendo hash de regresión
  legacy, longitud/clases/aislamiento v2, respuestas perdidas, concurrencia,
  revocación, consulta fallida y recuperación repetida de ambas versiones.
  `deno check --no-config` de la función completa y `git diff --check` aprobados.
- La CLI confirmó el despliegue remoto de los seis archivos de la función.
  No hubo migración SQL, cambios de secretos/flags/buckets, cuentas ficticias
  ni operaciones reales de venta/compra. La creación real de una cuenta nueva
  con el formato corto aún debe verificarse en una alta autorizada.
- Continuar por permisos granulares, acordando catálogo/alcance antes de ampliar
  la autorización efectiva. El piloto actual sigue limitado a sus tres módulos.

### Catálogo de permisos: primera etapa (17/11/2026)

- El usuario eligió **mostrar todos los módulos y subcategorías, habilitándolos
  por etapas con autorización real**. No volver a preguntar entre catálogo
  completo o mostrar únicamente los módulos del piloto.
- Agregar/Editar usuario ahora muestra los nueve módulos del catálogo existente.
  Cada uno se despliega para consultar sus secciones; Informes enumera Ventas,
  Compras, Flujo de caja, Kardex y Utilidad.
- Solo las casillas de Venta rápida, Inventario de consulta y Compras siguen
  habilitadas. Marcar una casilla asigna el módulo completo existente; desplegar
  sus secciones no cambia permisos. Proveedores sigue incluido en Compras.
  Se indica explícitamente que la asignación individual está pendiente.
- No se modificaron payloads, IDs de módulos, RLS/RPC/Edge ni rutas de acceso.
  No se habilitaron Informes, Configuración, Jugadores ni otros módulos por UI.
- Validación: **8 pruebas Flutter aprobadas** para formulario, conservación de
  selección al editar/desplegar, casillas pendientes deshabilitadas, gestión de
  personal y aislamiento de acceso. Análisis de cuatro archivos sin incidencias.
- DTD del proyecto no tenía apps conectadas al consultar. No se inició otra
  sesión ni se intervino en otros proyectos. El catálogo está guardado en código,
  pero **no se declara actualizado/verificado en los teléfonos**; aplicar con
  la siguiente ejecución del perfil de VS Code o actualización de la app,
  conservando datos. La contraseña corta sí está activa en el servidor.
- Próximo bloque: permiso real de Informes/Compras independiente. El catálogo
  visual por sí solo no satisface la autorización granular solicitada.

### Caja y turnos separada de Informes (17/11/2026)

- Se extrajeron los métodos operativos existentes a `CashOperationsPage`, con
  card y ruta propias. Los helpers de PDF/moneda se comparten con Informes,
  conservando también sus comprobantes de anulación y utilidad. No se duplicó
  una segunda implementación de retiros o cortes.
- Informes/Caja ya no carga conceptos ni turno ni ofrece altas, retiros o cortes:
  muestra flujo total, pagos de compras, crédito pendiente de pago, neto de
  efectivo y cobros por tarjeta/transferencia. No mezcla el fondo de un turno
  abierto con un periodo de informes arbitrario.
- Correcciones: importe realmente cobrado sin contar cambio entregado; separación
  de efectivo y otros medios; compras a crédito fuera de pagos; efectivo de compra
  según origen caja/cajero; fondo inicial en esperado/diferencia; fechas ISO,
  offsets y fechas UTC antiguas de SQLite; ventana exacta de apertura/cierre.
- Abrir turno exige cerrar expresamente el anterior. El corte total muestra
  diferencia y ofrece cerrar/abrir nuevo con fondo inicial, guardando ambos
  cambios atómicamente. No acepta importes vacíos, negativos, NaN o infinitos.
  Un turno ausente, cambiado o duplicado falla explícitamente.
- El retiro parcial guarda su salida y referencia en una transacción, por lo
  que se cuenta una vez. Los parciales anteriores guardados solo en JSON se
  consideran sin reescribirlos. Se excluyen de utilidad los retiros parciales
  identificados por su referencia, no por el texto libre del concepto.
- Reimpresión disponible para los movimientos de hoy sin nuevas escrituras.
  Se mantienen comprobantes de apertura/corte y elección de efectivo, tarjeta
  o transferencia al registrar gasto. Nuevas entradas de efectivo y pagos de
  cuentas por pagar todavía no están implementados.
- Se añadió Caja y turnos al catálogo (ahora diez módulos), **sin habilitarla
  para personal**. La ruta de personal sigue bloqueada, y Edge rechaza el módulo
  tanto al crear como al editar cuentas. La ruta administrativa también rechaza
  cuentas gestionadas y ausencia de sesión. No se modificó SQL ni Edge en esta etapa.
- Validación final: **11 pruebas Flutter**, **4 pruebas TypeScript** de guardas
  y análisis de diez archivos aprobados. Se corrigió durante las pruebas el ciclo
  de vida de los controladores del diálogo para no liberarlos durante su cierre.
  Los errores contables de Informes ahora muestran error/reintento explícito,
  no carga infinita. Las pruebas usan datos locales aislados, no cuentas reales.
- DTD del proyecto seguía sin aplicaciones conectadas. No se compiló/instaló
  APK ni se comprobó impresora o funcionamiento real entre teléfonos.
  **Los turnos siguen siendo locales**, sin sincronización remota implementada;
  no habilitar una caja compartida al personal hasta resolverlo.

### Existencias compartidas y promociones — fase 1

- Regla acordada: apartar al agregar al carrito, también en Venta rápida;
  liberar al quitar, cobrar o cancelar; caducar carritos rápidos sin actividad
  tras 15 minutos. **Solo Venta rápida vence por tiempo**; las reservas de
  mesas, comandas y cuentas personales se mantienen sin límite temporal y se
  liberan al quitar el consumo, cobrar/cerrar o cancelar. Política offline
  híbrida: reservar globalmente cuando haya conexión; permitir borradores
  provisionales desconectados y validarlos al reconectar. No prometer
  disponibilidad global durante una desconexión.
- Se añadió `StockRequirementCalculator`: producto simple consume su stock
  base; presentación consume las piezas de su producto padre; promoción consume
  todos sus componentes. La disponibilidad de promociones y presentaciones
  se calcula contra esos recursos, no contra el ID virtual de la promoción.
- `SalesRepository.getReservedQuantities()` ahora normaliza a productos base
  las órdenes locales de mesas/comandas y reservas temporales. Inventario,
  Venta rápida administrativa, mesas/comandas y Cuenta personal administrativa
  usan ese cálculo común para mostrar disponibilidad local coherente.
- Caso probado: 18 Coca-Cola + 20 Adobadas, promoción 1+1 = 18 promociones;
  reservar 4 promociones y una caja de 6 Coca-Cola deja 8 promociones y una
  caja completa disponibles. Pasó la prueba Flutter dirigida, análisis Dart de
  los archivos afectados y `git diff --check`.
- **Preparación local de fase 2:** `supabase/staff_global_stock_partial.sql`
  añade el cálculo de recursos físicos y el agregado servidor de cuentas,
  mesas/comandas y consumos de personal, además de una RPC transaccional para
  apartar carritos de Venta rápida por 15 minutos. PGlite verifica componentes,
  presentaciones, límite de reserva, rechazo por falta de stock y liberación.
  Es solo código local, todavía no conectado a las pantallas.
- **Pendiente antes de habilitar:** conectar todos los puntos de venta y sus
  ediciones/cancelaciones al servidor; revalidar atómicamente consumos de mesas,
  comandas y cuentas al guardar/cobrar; renovar/liberar carritos; emitir cambios
  Realtime y soportar borradores offline provisionales con resolución al
  reconectar. Los borradores offline de otro dispositivo no pueden verse hasta
  reconectarse. No se desplegó SQL de producción.
