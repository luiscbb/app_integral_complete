# App Integral POS

**App Integral POS** — Punto de venta para billar y comida: ventas rápidas, mesas de billar con cobro por tiempo, inventario, promociones, compras/proveedores y estadísticas. Funciona **offline-first** (SQLite local) con sincronización a **Supabase**.

> `version: 2.0.0+1` · SDK Dart `^3.7.2`

---

## Características

- **Venta rápida (PV)**: carrito con descuento de stock en tiempo real (incluye componentes de promos).
- **Mesas de billar**: cobro por tiempo (tarifa por hora) + consumo, con ticket PDF.
- **Inventario**: productos con categorías, costo/precio por pieza y por caja, foto.
- **Promociones**: se arman con varios productos; costo automático = suma de piezas; crear/editar/eliminar con foto.
- **Tickets PDF** dinámicos según ancho de papel (58 mm / 80 mm), con cajero, precio unitario e importe.
- **Sincronización Supabase** offline-first (productos, ventas, configuración, jugadores).
- **Tema personalizable**: el color primario se guarda en `billar_settings` y se restaura al reinstalar.

---

## Requisitos

- Flutter SDK compatible con Dart `^3.7.2`.
- Una cuenta y proyecto en [Supabase](https://supabase.com).

---

## Configuración inicial

### 1. Clonar e instalar dependencias

```bash
git clone https://github.com/luiscbb/app_integral_complete.git
cd app_integral_complete
flutter pub get
```

### 2. Credenciales de Supabase (`.env`)

Las credenciales **no están** en el código. Crea un archivo `.env` en la raíz (usa `.env.example` como plantilla):

```env
SUPABASE_URL=https://TU_PROYECTO.supabase.co
SUPABASE_ANON_KEY=tu_anon_o_publishable_key_aqui
```

Obtén estos valores en: **Supabase Dashboard → Project Settings → API**.

> El `.env` está en `.gitignore` y nunca se sube al repositorio.
> Alternativa para CI/builds: pasar las variables con `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`.

### 3. Esquema y Storage en Supabase

En **Supabase → SQL Editor**, ejecuta los scripts de la carpeta `supabase/` (en este orden la primera vez):

| Script | Para qué sirve |
|--------|----------------|
| `migrate_supabase.sql` | Tablas base (productos, ventas, settings…) |
| `add_primary_color.sql` | Columna `primary_color` en `billar_settings` (tema) |
| `add_categories_and_promo_items.sql` | Categorías de producto + componentes de promo |
| `create_storage_buckets.sql` | Buckets de imágenes (`product_images`, `promo_images`, `player_avatars`) + policies |
| `schema_players.sql` | Tablas de jugadores/partidas |
| `fix_rls.sql` | Ajustes de Row Level Security |
| `add_player_registration.sql` | Membresías y cuentas de jugadores |
| `add_staff_account_fields.sql` | Campos preparatorios de personal; no habilita cuentas |
| `add_sales_origin.sql` | Campo de origen de cada venta; ejecutar antes de actualizar la app |

Las ventas anteriores conservan el origen vacío. Este campo prepara la
separación por módulos, pero no concede ni restringe permisos por sí solo.

Los archivos SQL cuyo nombre termina en `_partial.sql` son borradores y no
deben ejecutarse en Supabase todavía. En particular, el control de revisiones
de inventario bloquearía los cambios de stock de las aplicaciones actuales:
primero es necesario integrarlo en todos los clientes y permitir al
administrador resolver los conflictos conservando los cambios pendientes.
El borrador de cuentas también bloquea las escrituras directas de membresías;
las operaciones de usuarios deben realizarse mediante funciones de servidor.
El borrador de compras limita la lectura por billar y módulo, y reserva las
escrituras directas al administrador; todavía falta integrar y auditar las
operaciones del personal.
El borrador `owner_transaction_sync_partial.sql` prepara operaciones atómicas
con solicitudes idempotentes para ventas y compras del administrador. El
cliente modificado ya depende de estas funciones, pero el borrador aún no está
validado ni desplegado: no debe ejecutarse ni distribuirse el cliente todavía.
Sin las funciones, las ventas y compras quedan pendientes de sincronización.
La recuperación atómica de promociones es experimental y permanece desactivada
por defecto. No compilar ni distribuir con `OWNER_ATOMIC_PROMO_SYNC=true`, ni
aplicar `owner_promo_atomic_partial.sql`, hasta coordinar todas las versiones
instaladas, migrar y probar las escrituras y validar el despliegue. El SQL
borrador bloquearía las ediciones de promociones de los clientes anteriores.
Las consultas `owner_sync_schema_diagnostic.sql` y
`account_isolation_diagnostic.sql` son de solo lectura.
`remote_security_diagnostic.sql` también es de solo lectura y muestra metadatos
de RLS, permisos anónimos, funciones privilegiadas y buckets de imágenes.
El diagnóstico del proyecto actual mostró políticas permisivas sin restricción
por billar en varias tablas y una restricción que comprueba si la cuenta es
administradora de algún billar, no necesariamente del billar de cada fila.
Un administrador activo podría acceder a datos de otro negocio. El borrador
`owner_business_scope_partial.sql` añade restricciones por billar a tablas
principales; por sí solo no protege todas las tablas, las cuentas ni Storage,
y no debe aplicarse por separado. Es necesario completar y probar las políticas
antes de usar cuentas separadas.
El borrador activa RLS y restringe las operaciones anónimas en las tablas que
abarca. Las ventas y compras preparadas rechazan productos de otro billar o
ausentes en el servidor; esas operaciones quedan pendientes hasta que el
producto correspondiente se sincronice.
La gestión de jugadores preparada requiere una membresía activa y sin cambio
de contraseña pendiente; para acciones de administrador también verifica la
configuración del propietario. Estos cambios de Edge aún no están desplegados.
Los tres buckets de imágenes actuales son públicos. El borrador
`private_image_storage_partial.sql` prepara su aislamiento, pero **no debe
ejecutarse**: el cliente aún usa URLs públicas y debe adaptarse antes.
Los borradores de personal para inventario, ventas y compras sustituyen la
restricción de propietario en sus tablas por controles por billar y módulo.
El borrador de propietario rechaza ejecutarse después de esas políticas para
evitar volver a bloquear al personal. Todos siguen siendo parciales.
El borrador de inventario restringe el acceso directo a productos por billar
y módulo, reserva las escrituras directas al administrador y prepara una
consulta de productos para venta sin costos. El cliente de personal todavía no
está conectado a esa consulta; no aplicar el borrador por separado.
La edición preparada registra los valores anteriores y nuevos y rechaza
versiones obsoletas, evitando sobrescribir cambios de otro administrador.
El borrador de identidad de negocio rechaza identificadores duplicados o
membresías sin propietario, y conserva la reserva del identificador aunque
se elimine la configuración. Tampoco reactiva automáticamente una membresía
al guardar la configuración. Es necesario revisar esos casos antes de aplicarlo.
La resolución de acceso y la descarga de configuración fijan el token de
la sesión inicial y descartan resultados si cambia la cuenta o el token.
Un error de descarga ya no se interpreta como una configuración inexistente:
en el inicio se conserva la sesión y se permite reintentar. Después de una
vinculación verificada, el propietario puede abrir sin conexión su base local
existente; la primera vinculación requiere conexión.
Cada SQLite aislado registra su cuenta y billar y se comprueba antes de abrirlo,
para impedir que una colisión de nombres en Windows abra datos de otro ámbito.
Una base existente sin identidad local ni propietario anterior verificado se
conserva, pero se rechaza hasta revisarla; no se asigna automáticamente.
Al iniciar sesión o abrir la aplicación, si existe la tabla de membresías se
requiere una membresía administradora activa y visible para el negocio del
propietario. La ausencia de una fila visible no permite recuperar el acceso
solo por tener configuración. Si la tabla no existe, se conserva la
compatibilidad anterior. Antes de actualizar una instalación, hay que
comprobar que la membresía del propietario sea activa y visible con su sesión.
La sección Personal de Configuración ya conecta los formularios de creación,
recuperación, edición y activación con el repositorio, pero permanece bloqueada.
Estos flujos se probaron con servicios simulados, no con Supabase Auth real.
La creación y el acceso de personal no deben habilitarse hasta completar los
permisos, el aislamiento de la sincronización y las pruebas reales. El
repositorio conserva las solicitudes por administrador y billar, comprueba la
sesión antes de entregar el resultado y no guarda la contraseña. Una solicitud
solo debe retirarse después de confirmar la entrega del resultado.
Las ventas, jugadores, retiros y movimientos pendientes se filtran por billar; el ciclo
automático se detiene si cambia la sesión, y las subidas de ventas y compras
conservan el token con el que comenzaron. Si cambia la sesión durante la
subida, el registro local permanece pendiente. La cola preparada conserva la
solicitud tras una respuesta perdida y evita importar su copia remota antes del
reintento. Los envíos antiguos con resultado incierto no se pueden identificar
automáticamente. Esta preparación no sustituye el aislamiento de todos los
datos locales y pendientes por cuenta.
Las operaciones que usan `SyncSessionGuard` también rechazan un cambio de
billar A→B→A o una nueva sesión de la misma cuenta, aunque coincida el token.
Esta protección no está conectada a todas las operaciones de la aplicación.
Los informes locales de ventas, detalles de venta, movimientos de inventario
y retiros filtran por billar; también lo hacen las consultas y anulaciones
locales del historial de ventas. El historial, informes y sincronización de
compras solo incluyen las identificadas con el billar actual. Las compras
locales antiguas sin billar se conservan en SQLite, pero se omiten de los
informes, saldos y sincronización y no se asignan automáticamente.
Las consultas y operaciones locales de mesas comprueban el billar. La creación
evita reemplazar mesas existentes y la clave local combina el billar y el
identificador, igual que en Supabase. La migración conserva mesas abiertas y
pedidos.
Las reservas se filtran por el billar del producto relacionado, incluso las
antiguas; las filas cuyo producto no existe se conservan sin utilizar.
Las consultas y modificaciones de reservas y las operaciones de mesas del
repositorio de ventas comprueban la cuenta y el billar durante la operación. Esto
no identifica al autor ni sustituye el aislamiento por cuenta. La anulación
local agrupa stock, movimientos y marcas de cancelación en una transacción;
si falta un producto o componente, se rechaza sin cambios parciales. El cierre
de venta guarda historial, detalles, movimientos y liberación de reservas en
una transacción y rechaza cambios de cuenta o billar durante ella. El descuento
de stock y la sincronización siguen fuera de esa transacción.
Al restaurar el carrito de venta rápida solo se incluyen sus propias reservas,
no las reservas de cuentas personales.
La cola local antigua `pending_sales` solo sincroniza filas identificadas con
la cuenta y billar originales. Las filas anteriores sin identidad se
conservan sin sincronizar y no se asignan al vincular la base.
Al iniciar se conserva una copia local del identificador y la configuración
del negocio antes de modificarlos; no se copia el PIN. La vinculación preparada
exige que el billar coincida con esa copia. Esto no recupera valores que ya se
hubieran sobrescrito.
El inicio selecciona preferencias y bases separadas por cuenta y billar,
con rechazo de transacciones cuando cambia el ámbito. Tras cerrar sesión debe
cerrarse y abrirse la aplicación antes de acceder con otra cuenta. La copia de la
base anterior conserva el archivo original y exige un propietario ya vinculado.
La migración de preferencias comprueba el propietario, conserva los
valores existentes y no sobrescribe cambios ya realizados en el nuevo ámbito.
El arranque integrado se ha probado con servicios simulados en Windows; falta
validarlo en Android y con Supabase real. La base aislada aún no soporta cursores.
La vinculación requiere verificar en línea al administrador y rechaza datos de
otros billares o solicitudes pendientes de otras cuentas. Tras la confirmación,
asigna al billar original los registros de negocio sin identificador; las
compras y ventas rápidas antiguas sin identidad siguen sin sincronizarse.
La sincronización de movimientos de inventario fija el token y billar del
ciclo; si cambia la sesión, conserva pendientes y descarta la página recibida.
Las descargas de compras, ventas y retiros conservan el token inicial y
descartan la transacción local si cambia la cuenta o el billar, o si reciben
registros de otro billar.
La descarga de mesas conserva las filas locales ausentes en una respuesta
parcial; las eliminaciones se propagan mediante su marca de borrado. Las
descargas y subidas de mesas fijan la sesión inicial y no envían mesas de otro
billar; si cambia la sesión, los cambios locales permanecen pendientes.
La descarga de productos tampoco elimina registros ausentes en una respuesta
parcial: los archivados se propagan mediante `is_active`. Un borrado físico
antiguo en la nube no se propaga automáticamente a otros dispositivos.
El catálogo local y las colas de productos se filtran por billar. Las subidas
fijan la sesión y conservan cambios pendientes si esta cambia; la cola de
archivado solo se retira cuando el servidor confirma el producto. Las colas
antiguas de productos aún no identifican a la cuenta que originó cada cambio.
La descarga de proveedores limita las relaciones al billar consultado y no
borra relaciones ausentes de una respuesta parcial. Por ahora, eliminar una
relación en otro dispositivo no la elimina automáticamente de la caché local.
Las comprobaciones de proveedores en el cliente no sustituyen las políticas
del servidor; la sustitución de relaciones en la nube aún no es transaccional.
Los cambios nuevos de proveedores y sus relaciones se guardan en una cola
local con el usuario y billar originales y se reintentan con esa misma cuenta.
Los cambios anteriores a esta cola no pueden identificarse automáticamente.
Los proveedores se archivan localmente, sin borrar compras ni relaciones. El
borrador `provider_delete_idempotent_partial.sql` prepara el archivado
idempotente en la nube y todavía no debe desplegarse. Sin esa función, la
operación queda pendiente: nunca se recurre al borrado físico. Los borrados
antiguos en cola reciben un identificador; si el proveedor ya fue borrado
físicamente en la nube, quedan pendientes para revisión.
El cliente preparado de Compras de personal usa una cola separada
`staff_provider_operations` (SQLite 53) para altas, ediciones y archivados
auditados mediante la RPC
[`apply_staff_provider_operation`](supabase/staff_provider_operations_partial.sql).
Persiste UUID, ID de proveedor, condiciones de pago y relaciones antes de
enviar; una respuesta perdida o inválida conserva la misma solicitud para
recuperarla. No escribe en la caché ni en la cola del propietario. Compras está
conectado al portal y a su ruta solo bajo integración explícita y permiso
`purchases`; el acceso normal de personal permanece deshabilitado.
La acción de verificar cierre requiere confirmación y la RPC preparada en
[`staff_purchase_resolution_partial.sql`](supabase/staff_purchase_resolution_partial.sql),
que debe instalarse después de las RPC de compras y proveedores. Si la operación
ya se aplicó, recupera su comprobante sin cancelarla. Si no, inserta/bloquea la
misma fila de solicitud y sella su UUID para impedir peticiones tardías. Solo un
cierre validado y confirmado en SQLite libera el pendiente; no se borra el
payload ni se interpreta un error de red como rechazo definitivo. SQLite sigue
en 53. El SQL preparado no se despliega ni se habilitan permisos con estos cambios.
Para el proyecto diagnosticado sin cuentas de personal, el archivo completo
[`staff_rollout_install.sql`](supabase/staff_rollout_install.sql) agrupa la
preparación de base de datos en una transacción y devuelve el diagnóstico.
Antes de ejecutarlo en SQL Editor, cerrar la app en los dispositivos.
No ejecutar los borradores por separado: el lote valida prerrequisitos y
mantiene cerrados los endpoints de personal; no activa Edge ni el cliente.
Se regenera con `node supabase\build_staff_rollout.cjs` y se valida con
`node --test test\staff_rollout_install_test.cjs`.
La creación recuperable usa un secreto de servidor: rotarlo con solicitudes
pendientes impide recuperarlas y requiere un procedimiento de resolución antes
de habilitar la función. No compartas ese secreto por chat ni lo guardes en la app.

Las altas nuevas de personal reciben una contraseña temporal de **14 caracteres**,
con mayúsculas, minúsculas, números y símbolos, sin `0/O` ni `1/I/l`.
El primer cambio de contraseña sigue siendo obligatorio. El servidor guarda
`staff_credential_version: 2` en los metadatos de aplicación de Auth; al recuperar
una solicitud consulta la versión de la cuenta existente, sin cambiar su contraseña.
Las cuentas anteriores sin ese dato conservan la derivación original de 47 caracteres.
Una versión desconocida o un fallo de consulta bloquea la entrega con error
reintentable; no se sustituye por una contraseña nueva. No requiere migración SQL,
rotación del secreto ni actualizar la app instalada.

En Agregar/Editar usuario se muestra el catálogo de diez módulos con
subcategorías desplegables. Pueden asignarse Venta rápida, Inventario de consulta,
Compras/proveedores y cada subcategoría de **Informes**. La casilla de Informes
selecciona o desmarca sus cinco permisos hijos; no guarda el permiso amplio
legacy `reports`. Los demás módulos, incluida Caja para personal, siguen
bloqueados. Ver una opción en el catálogo no concede acceso.

#### Informes: permisos independientes

Se pueden asignar Ventas (`reports_sales`), Compras (`reports_purchases`),
Flujo de caja (`reports_cash_flow`), Kardex (`reports_kardex`) y Utilidad
(`reports_profit`), individualmente o todos desde la casilla del módulo.
La misma página de consulta carga únicamente el informe seleccionado y
autorizado; no monta pantallas administrativas ni sus acciones.

[`staff_reports.sql`](supabase/staff_reports.sql) implementa las cuatro consultas
nuevas con membresía vigente, aislamiento por billar, campos limitados,
rango máximo de 366 días y páginas de 50 para Ventas/Kardex. Flujo y Utilidad
devuelven resúmenes completos. Kardex no revela costos. Utilidad requiere costos
históricos disponibles; si hay salidas antiguas sin clasificación, no calcula
una utilidad ficticia. Aportes y retiros de capital no se consideran ganancias
ni gastos. Los datos son los sincronizados, no operaciones pendientes de otro teléfono.

La casilla **Informes > Compras** persiste `reports_purchases` en `allowed_modules`.
No implica `purchases` ni `reports`: una cuenta puede consultar este informe sin
operar compras ni ver otros informes. La card original Informes abre una página
dedicada de solo consulta, no la página administrativa.

La consulta requiere conexión y muestra compras no anuladas, totales de todo el
rango, importes pagados/saldos registrados y páginas de 50 registros por ID
descendente. El rango máximo es de 366 días; el total comprado no equivale a
salida de efectivo y una compra a crédito no se presenta como pagada.
El informe no anula, registra pagos ni abre proveedores completos.

La RPC [`staff_purchase_report.sql`](supabase/staff_purchase_report.sql) limita
billar, campos, fechas y paginación. Comprueba la membresía activa y el permiso;
el cliente confirma nuevamente sesión/permiso antes de publicar resultados.
No se amplían las políticas SELECT directas de compras/proveedores.

Para instalaciones existentes, el generador produce
[`staff_reports_update.sql`](supabase/staff_reports_update.sql): amplía la
constraint/reserva/edición desde fuentes canónicas e instala informes y Caja
compartida administrativa. No modifica cuentas ni solicitudes existentes.
**No usar la instalación inicial con personal existente.** Verificar primero
[`staff_reports_diagnostic.sql`](supabase/staff_reports_diagnostic.sql)
y el estado vigente de [`AVANCE_AISLAMIENTO.md`](AVANCE_AISLAMIENTO.md) para no
repetir despliegues confirmados. Actualizar el cliente de ambos dispositivos
conservando sus datos y desplegar `player-admin` antes de asignar permisos.
Ningún permiso nuevo se asigna automáticamente.

#### Caja y turnos

El inicio administrativo tiene una card **Caja y turnos**. Ahí están los
retiros/gastos, conceptos, apertura, corte parcial y cierre; **Informes > Caja**
queda solo para consultar el flujo, sus totales y medios de cobro.

El efectivo esperado incluye el fondo inicial y solo los cobros/pagos en efectivo
de ese turno. Tarjeta y transferencia participan en el flujo total, no en el cajón;
las compras a crédito no se cuentan como pagos. Las compras de efectivo pagadas
directamente por el cajero tampoco salen del cajón.

Hay **una caja compartida por negocio**, con apertura/cierre y movimientos en
línea. [`shared_cash.sql`](supabase/shared_cash.sql) mantiene un único turno
abierto, identidad de Auth, movimientos clasificados y solicitudes idempotentes.
Los aportes manuales aumentan el efectivo, pero no ventas/utilidad. Las salidas
distinguen gasto del negocio, retiro de capital y corte parcial; solamente el
gasto afecta utilidad. No se duplican en la tabla de retiros legacy.

Abrir un turno no cierra otro automáticamente. El corte total pide efectivo
contado, muestra la diferencia y permite elegir **Cerrar y abrir nuevo turno** con
fondo inicial explícito. Ambos cambios se guardan en una sola transacción remota.
Los retiros parciales descuentan una sola vez y no se convierten en gasto de
utilidad por el hecho de retirar efectivo.

Antes de abrir/cerrar se bloquean las operaciones locales pendientes; al cerrar
también se exige confirmar que los demás teléfonos estén sincronizados.
El servidor no puede conocer ventas aún desconectadas de otro dispositivo:
el cierre conserva una fotografía inmutable y el histórico marca **requiere
conciliación** si posteriormente cambian sus operaciones. No se presenta ese
corte como garantía de efectivo físico ni se reescribe su diferencia.

Una respuesta perdida conserva la solicitud en SQLite por actor/billar.
Reintentar usa el mismo UUID. Resolver/cancelar no revierte un movimiento ya
aplicado y bloquea la ejecución futura de una solicitud cancelada. No registrar
otra vez manualmente la operación mientras su resultado siga pendiente.

La pantalla reutiliza las operaciones/comprobantes administrativos, con histórico
paginado de turnos y movimientos. Se pueden reimprimir los cierres compartidos
del histórico y los movimientos del día sin registrar nada otra vez.
Informes administrativos integra una caché separada de movimientos compartidos,
sin mezclarlos con el cierre de un turno local antiguo. Sin conexión advierte
que esa caché puede estar incompleta y no permite emitir utilidad como actualizada.

Los movimientos de hoy permiten reimprimir su comprobante sin registrarlos de
nuevo. Se conservan las vistas previas PDF de apertura y cortes. La impresión
física todavía requiere prueba con la impresora real.

**Límites actuales:** Caja no está habilitada para personal; su permiso remoto
independiente sigue pendiente. Los turnos locales anteriores se conservan:
si hay uno abierto se debe cerrar explícitamente antes de pasar a la caja
compartida; no se importan ni duplican automáticamente. Faltan pagos/abonos
vinculados de cuentas por pagar y la prueba física de impresora/entrega de caja.
No volver a registrar como gasto manual una
compra ya pagada: su pago ya está incluido en el flujo.

#### Activación del piloto de personal

Solo después de confirmar el diagnóstico de instalación:

1. En **Edge Functions > Secrets** del mismo proyecto, configurar
   `STAFF_PILOT_ENABLED=true` y, si aún no existe, `STAFF_CREATION_HMAC_KEY`
   con 32 bytes aleatorios criptográficos codificados como 64 caracteres
   hexadecimales. No rotar una clave existente ni compartir su valor.
   Si falta, generar el valor localmente y copiarlo solo al campo del secreto:

   ```powershell
   node -e "console.log(require('node:crypto').randomBytes(32).toString('hex'))"
   ```

   No pegar la salida en el chat ni guardarla en archivos del repositorio.
2. Desde la raíz del repositorio, autenticar la CLI y desplegar los seis archivos
   de la función mediante sus imports, sin Docker:

   ```powershell
   npx supabase login
   npx supabase functions deploy player-admin --remote=TU_PROJECT_REF --use-api
   ```

   Sustituir `TU_PROJECT_REF` por la referencia del proyecto del diagnóstico.
   No usar `--prune` ni desactivar la verificación JWT.
3. Confirmado el despliegue, ejecutar completo
   [`staff_pilot_activation.sql`](supabase/staff_pilot_activation.sql) en SQL
   Editor y revisar `pilot_permissions`. Los endpoints de creación/cambio de
   cuentas solo deben permitir ejecución al servicio; ningún endpoint del
   piloto debe permitir `anon`.
4. Para compilar e instalar el piloto en dispositivos Android autorizados desde
   Windows, usar el script dedicado. Comprueba los dispositivos, siempre activa
   el flag y compara el SHA-256 instalado con el APK compilado:

   ```powershell
   .\scripts\install_staff_pilot.ps1 -DeviceId 0118caba0507,SOSPIROA60L4223004563
   ```

   Sustituir los identificadores por los destinos autorizados. No usar un build
   genérico sin el flag para reemplazar una instalación de prueba del piloto.
   El script elimina el atributo de solo lectura de los assets generados en
   `build/app/intermediates/flutter/debug/flutter_assets`, sin tocar los assets
   originales, para permitir que Flutter los regenere.
   Para compilar sin instalar:

   ```powershell
   flutter build apk --debug --no-pub --dart-define=STAFF_PILOT_ENABLED=true
   ```

   La disponibilidad global de Mesas y Comandas para personal está en un
   piloto separado, desactivado por defecto: `STAFF_TABLE_GLOBAL_STOCK=true`.
   Requiere que el proyecto Supabase tenga instalada la RPC
   `staff_stock_context_snapshot`. Con ella activa, la pantalla permite
   actualizar las existencias; sin conexión muestra la última referencia
   confirmada para ese servicio y avisa que puede estar desactualizada. Si no
   existe una referencia, muestra `SIN DATO` y mantiene los consumos offline
   pendientes de validación.

   El catálogo de Mesas y Comandas también puede consultarse con permiso de
   Venta rápida; sin permiso de consumo, las tarjetas no permiten modificar
   la cuenta. El cobro de personal en estas pantallas está en preparación y
   requiere `STAFF_TABLE_RESERVED_CHECKOUT=true`, desactivado por defecto.
   No habilitarlo en producción: faltan la coordinación integral de las
   escrituras de stock y su validación en la base real. La interfaz conserva
   cualquier solicitud de cobro incierta para su recuperación en línea.

   Instalar únicamente como actualización autorizada, sin desinstalar ni
   borrar datos. Sin el flag, la gestión y el acceso de personal siguen cerrados.
   En VS Code, el perfil **App Integral (Supabase)** de
   [launch.json](.vscode/launch.json) incluye el flag del piloto. Después de
   cambiar ese argumento hay que detener la ejecución y arrancar de nuevo
   con F5; hot reload/restart conserva los argumentos de la sesión anterior.
   Para depurar los dos teléfonos conectados, elegir **Ambos telefonos (piloto)**:
   inicia **Personal - M2004J19C** y **Administrador - A60L**, cada uno con
   destino explícito y el flag del piloto. En **Consola de depuración**, usar
   **Sesión de depuración** para cambiar los registros visibles.
   Los nombres no cambian la cuenta iniciada en cada teléfono.
   Detener una sesión del compuesto detiene ambas; también pueden iniciarse
   individualmente con sus respectivos perfiles.

El piloto permite Venta rápida, Inventario de consulta y Compras/proveedores.
El inicio de personal comparte el encabezado y las cards del administrador,
pero muestra solo los módulos asignados e integrados, junto con el usuario
conectado y el nombre, logo privado y color del negocio. Conserva sus rutas
protegidas: ver las mismas cards no concede permisos administrativos.
Para actualizar un piloto existente, ejecutar únicamente
[staff_business_profile.sql](supabase/staff_business_profile.sql) antes de
actualizar la app. Esta función solo devuelve identidad visual del billar de
la membresía activa; no abre la tabla de configuración ni sus escrituras.
La instalación agrupada ya incluye esta función para proyectos nuevos.
**No volver a ejecutar la instalación agrupada con cuentas de personal existentes.**
La API rechaza asignar otros módulos incluso si se omite el formulario.
Las pruebas con cuentas autorizadas, revocación y operaciones reales siguen
siendo necesarias antes de distribuir la app.

El borrador `operational_audit_partial.sql` prepara un registro transaccional
de cambios en ventas, compras, productos, movimientos, retiros y configuración,
visible solo para administradores activos del billar. Registra la cuenta que
envió el cambio, que no demuestra quién realizó una operación offline antigua;
las operaciones de servicio sin identidad autenticada quedan sin actor. No
desplegarlo ni considerarlo auditoría completa hasta resolver la procedencia,
los permisos y las demás operaciones.

### 4. Ejecutar

```bash
flutter run
```

Si la app muestra *"Faltan credenciales de Supabase"*, revisa que el archivo `.env` exista y tenga los valores correctos.

---

## Estructura del proyecto

```
lib/
├── core/                # servicios, tema, base de datos, widgets compartidos
│   ├── database/        # SQLite (database_helper.dart) y migraciones
│   ├── services/        # sincronización y repos remotos (Supabase)
│   └── storage/         # preferencias locales
├── features/            # módulos por dominio
│   ├── sales/           # mesas de billar, promos, tickets PDF
│   ├── quick_sale/      # venta rápida (PV)
│   ├── inventory/       # productos y categorías
│   ├── purchases/       # compras y proveedores
│   ├── players/         # jugadores y partidas
│   └── stats/           # historial y estadísticas
└── main.dart            # arranque: carga .env + inicializa Supabase
supabase/                # scripts SQL de esquema y storage
```

---

## Notas

- **Offline-first**: la app guarda en SQLite y sincroniza a Supabase cuando hay conexión. La base local migra sola al abrir (versión de esquema en `database_helper.dart`).
- **Íconos de la app**: generados con `flutter_launcher_icons` desde `assets/baumar_8_personal-sf.png` (`dart run flutter_launcher_icons`).
- **Seguridad**: nunca subas el `.env`. Si una key se filtra, rótala en el panel de Supabase.

### Pruebas SQL locales

Las pruebas aisladas de migraciones y permisos requieren Node.js 22.12 o
posterior y `@electric-sql/pglite` 0.5.16. Después de instalarlo localmente,
ejecuta:

```powershell
node --experimental-strip-types --test test\business_owner_guard_test.cjs test\operational_audit_test.cjs test\product_stock_conflict_guard_test.cjs test\product_stock_conflict_resolution_test.cjs test\provider_delete_idempotent_test.cjs test\staff_account_creation_test.cjs test\staff_module_rls_test.cjs test\staff_inventory_rls_test.cjs test\staff_purchases_rls_test.cjs test\staff_sales_rls_test.cjs test\staff_sale_recording_test.cjs test\sales_origin_schema_test.cjs test\player_admin_permissions_test.ts test\staff_identity_test.ts test\staff_creation_key_test.ts test\staff_creation_workflow_test.ts
```

---

## 🏛️ EGM Architecture Blueprint

### System Overview
App Integral POS is an offline-first multi-tenant retail and billiard management system. The architecture is organized according to the Elephant-Goldfish Model (EGM) contracts:
- **Core Infrastructure (`lib/core`)**: Handles offline SQLite storage, background outbox queues, conflict-free synchronization with Supabase, dynamic theme management, and role-based route gating (`StaffRouteGate`).
- **Domain Features (`lib/features`)**: Implements clean architecture separation for sales, billiard tables, point of sale counter, inventory, purchases, VIP client credit accounts, and tournaments.
- **Backend (`supabase`)**: Cloud Postgres database with declarative Row Level Security (RLS) policies, change triggers, and Deno Edge Functions.

### Subdirectories & System Boundaries
- [lib](./lib/README.md) - Application source root: lifecycle bootstrap, dependency providers, and global routing.
- [lib/core](./lib/core/README.md) - Cross-cutting technical infrastructure: SQLite, sync services, preferences, and security gates.
- [lib/features](./lib/features/README.md) - Business domain packages: auth, sales, quick sale, inventory, purchases, cash, players, and reports.
- [supabase](./supabase/README.md) - Backend database schemas, RLS policies, audit logs, and Edge Functions.

### Global Invariants
- **Offline-First Guarantee**: Every operational transaction (sales, table orders, inventory movements, cash cuts) must successfully persist to local SQLite and generate an idempotent outbox record before network sync is attempted.
- **Role Isolation**: Staff accounts are strictly constrained by `StaffRouteGate` and Supabase RLS policies; administrative configurations and schema modifications require owner-level credentials.
- **Multi-Tenant Scoping**: All queries and synchronization operations must be explicitly scoped to the active `business_id` to prevent cross-tenant data leakage.

### Global Side Effects
- Reads/writes to local SQLite databases in the application sandbox.
- Two-way HTTPS REST & WebSocket Realtime synchronization with Supabase cloud instances.
- Bluetooth and network communication with ESC/POS thermal printers.

### System Verification
- Run: `flutter test`

