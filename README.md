# Tocó

**La sorpresa comienza aquí**

Aplicación Flutter para organizar intercambios de regalos familiares. Incluye bienvenida, autenticación y un dashboard de grupos, invitaciones e intercambios para Android y web.

## Preparar un clon limpio

1. Instala Flutter estable 3.50.1 (Dart 3.14.0), Android Studio, el SDK de Android y las herramientas de línea de comandos. Usa un JDK compatible con AGP 9.3 y configura el SDK Android en Flutter si la detección automática falla.
2. Ejecuta `flutter doctor -v` y, si corresponde, `flutter doctor --android-licenses`. El comando de compilación de Flutter prepara `android/local.properties` y los archivos locales del Gradle Wrapper. Usa los comandos de Flutter desde la raíz del proyecto.
3. Descarga la configuración Android del registro existente, siguiendo los pasos de abajo. La configuración Dart de Android y web ya está en el repositorio.
4. Ejecuta `flutter pub get`. Conserva `pubspec.lock` para usar las mismas resoluciones de dependencias.
5. Ejecuta las comprobaciones:

   ```sh
   dart format lib/main.dart lib/app lib/core lib/features lib/shared test
   flutter analyze
   flutter test
   flutter build web
   flutter build apk --debug
   ```

   Los artefactos quedan en `build/web/` y `build/app/outputs/flutter-apk/app-debug.apk`. Si se reproduce un fallo del diagnóstico de compatibilidad WASM, registra el mensaje y verifica el destino JavaScript con `flutter build web --no-wasm-dry-run`. La distribución Android requiere una firma de lanzamiento propia.

### Configuración Android de Firebase

En Firebase Console, abre **Configuración del proyecto → General → Tus apps** en `toco-aaae8`. Selecciona la app Android `com.toco.intercambios` y descarga `google-services.json` a `android/app/google-services.json`. Comprueba que el JSON corresponde a ese paquete, al proyecto `toco-aaae8` y al ID de app que declara `firebase.json`. El archivo es local y Git lo ignora. Para CI, aprovisiónalo antes del build.

Con Firebase CLI instalada y una sesión con acceso al proyecto, la descarga equivalente desde la raíz es:

```sh
firebase apps:sdkconfig ANDROID 1:588967488053:android:fb4a4a6c6aead85c0fdf7c --project toco-aaae8 --out android/app/google-services.json
```

La fase usa el proyecto existente con Spark. La descarga solamente lee la configuración de la app. La compilación web produce archivos locales. Antes de incorporar autenticación o datos reales, revisa los proveedores y dominios autorizados de Authentication y las reglas activas de Firestore en Firebase Console.

### Identificador y certificados Android

El paquete actual es `com.toco.intercambios`. Su registro en Firebase incluye las huellas SHA-1 y SHA-256 del certificado de depuración utilizado para validar la migración.

El registro Firebase de `com.example.intercambio_navideno` se conserva. Android reconoce ambos paquetes como aplicaciones distintas, por lo que un APK de `com.toco.intercambios` se instala por separado de la aplicación provisional. Antes de distribuir una versión firmada, registra en la ficha de `com.toco.intercambios` las huellas SHA-1 y SHA-256 del certificado de distribución y descarga de nuevo `google-services.json`. Mantén la clave de firma privada fuera de Git.

## Probar autenticación y perfiles localmente

Desde la raíz, inicia los emuladores con Firebase CLI. Los comandos usan Auth en el puerto 9099 y Firestore en el 8080.

```sh
firebase emulators:start --only auth,firestore --project toco-aaae8
```

En otra terminal, inicia Flutter para web o para un emulador Android.

```sh
flutter run -d chrome --web-hostname localhost --web-port 5000 --dart-define=TOCO_USE_EMULATORS=true
flutter devices
flutter run -d <id-del-emulador-android> --dart-define=TOCO_USE_EMULATORS=true
```

La web usa `localhost` y Android Studio usa `10.0.2.2` para acceder a los emuladores del equipo. La excepción HTTP de Android es exclusiva de la variante de depuración y se limita a direcciones locales. Las pruebas de registro, verificación y recuperación deben usar direcciones ficticias, por ejemplo `ana@example.test`. Auth Emulator muestra los enlaces de verificación y recuperación en la terminal. Ábrelos y vuelve a Tocó para usar «Ya verifiqué mi correo». En el emulador web, la ventana de Google permite elegir una identidad simulada. Para probar Google con el SDK nativo en Android se necesita un dispositivo con servicios de Google, un certificado registrado y una cuenta autorizada.

Para ejecutar las pruebas de reglas desde PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1
```

El lanzador usa `demo-toco-reglas` con Auth en `19099`, Firestore en `18080`, hub en `14400`, logging en `14500` y WebSocket en `19150`. Copia las reglas y los índices a una carpeta temporal, configura `TOCO_TEST_PROJECT` y comprueba que esos puertos estén libres. Puede ejecutarse mientras el entorno manual sigue activo. La suite verifica el proyecto, el hub y sus servicios antes de crear cuentas ficticias.

Las pruebas `flutter test` usan repositorios simulados. La prueba Node verifica las reglas locales con identidades sintéticas de Auth Emulator y operaciones del emulador de Firestore.

### Firebase en producción

La compilación normal usa Authentication de `toco-aaae8` y deja la escritura de perfiles deshabilitada. Para publicar el módulo de perfiles, revisa y despliega las reglas bajo autorización expresa y habilita su repositorio en la aplicación. El perfil usa `users/{uid}`, se crea después de verificar el correo y conserva `createdAt` al sincronizar cambios. El documento solo admite los campos del perfil. Los roles de grupo tendrán su propio modelo cuando se incorporen.

Los dominios autorizados comprobados son `localhost`, `toco-aaae8.firebaseapp.com` y `toco-aaae8.web.app`. Para un futuro dominio, agrégalo en **Firebase Console → Authentication → Settings → Authorized domains** sin protocolo ni puerto. En Safari, toca «Continuar con Google» directamente y permite la ventana emergente si queda bloqueada. También puedes iniciar sesión por correo y contraseña. Si se decide ofrecer redirección en el futuro, configura primero el dominio de autenticación y el URI OAuth `https://<dominio>/__/auth/handler` según la guía [de Firebase para navegadores con almacenamiento de terceros restringido](https://firebase.google.com/docs/auth/web/redirect-best-practices).

En Android, vuelve a descargar `google-services.json` para `com.toco.intercambios` después de añadir una huella de un nuevo certificado. El certificado de distribución requiere sus propias huellas SHA-1 y SHA-256 en **Configuración del proyecto → Tus apps → Tocó Android**.

## Fase 3.4 en local

La aplicación conecta los perfiles, grupos, invitaciones e intercambios a Firestore cuando se compila con `TOCO_USE_EMULATORS=true`. El build normal conserva Authentication de `toco-aaae8` y muestra el dashboard con el acceso a los datos de esta fase deshabilitado hasta que se autorice la puesta en producción.

### Prueba manual

1. Usa las instrucciones de emuladores de la sección anterior. Trabaja con dos cuentas ficticias nuevas, por ejemplo `ana@example.test` y `luis@example.test`, y verifica sus correos mediante el enlace que imprime Auth Emulator.
2. Desde la primera cuenta, crea un grupo y comprueba el rol **Propietario** en su detalle. Genera una invitación y copia tanto el código como el enlace.
3. En otro perfil de navegador, abre el enlace antes de iniciar sesión. Regístrate y comprueba que ves **Verifica tu correo**. Completa la verificación en otra pestaña, vuelve a la pestaña de Tocó y pulsa **Ya verifiqué mi correo**. Debe aparecer **Confirma tu invitación** con la cuenta que la recibirá. Pulsa **Aceptar invitación** para ir al Dashboard con el grupo. Como alternativa, usa **Unirme a un grupo** e introduce el código. El código dura normalmente 24 horas y solo sirve una vez.
4. En el detalle que ve el propietario, cambia el rol de la segunda cuenta de integrante a administrador y prueba la edición. Revoca un código sin usar y comprueba que la segunda cuenta no puede canjearlo. Usa **Actualizar** o vuelve a abrir la pantalla para ver cambios hechos en otra sesión.
5. Como propietario o administrador, crea un intercambio en borrador. Prueba un intercambio sin presupuesto y uno con importe en MXN. Abre y cierra inscripciones. La pestaña **Intercambios** del dashboard muestra los próximos intercambios que salieron del borrador.
6. Comprueba que el integrante puede abandonar el grupo y que el propietario conserva su membresía. Repite en una ventana pequeña, en horizontal y con texto ampliado.

### Apertura directa y persistencia de invitaciones

Antes, Flutter podía quitar el fragmento de la URL antes de que la pantalla de arranque lo leyera. El código capturado solo vivía en memoria y, después de la verificación, se mostraba el Dashboard con una tarjeta que requería otro paso. Ahora la página web captura el enlace antes de cargar Flutter. Tocó guarda un código pendiente en el almacenamiento local del mismo origen en web y en las preferencias privadas de la aplicación en Android. Se asocia al UID de la primera cuenta que continúa el flujo, incluso mientras verifica su correo. La revisión tiene prioridad una vez verificada la cuenta. El canje pide confirmación y vuelve a comprobar el código en Firestore. Aceptar con éxito o cancelar elimina la invitación guardada.

- En Chrome, abre un enlace nuevo y recarga con la barra de direcciones en la misma página y origen, incluso si ya desapareció el fragmento. Repite antes de iniciar sesión, durante la verificación y desde la confirmación. Usa un código diferente para cada canje. Cierra y reabre la app para comprobar que el código aceptado o cancelado ya no reaparece.
- Abre una invitación como la primera cuenta y elige **Cambiar de cuenta**. Con otra cuenta verificada debe aparecer el aviso de invitación pendiente en otra cuenta. Vuelve a la primera cuenta para revisar el código, o cancela y abre de nuevo el enlace con la cuenta deseada.
- Para Safari en iPhone, repite en un origen HTTPS de prueba autorizado con un backend de pruebas accesible desde el teléfono. La compilación local apunta a `localhost`, que desde el iPhone es el propio teléfono. Conserva el mismo origen y perfil de Safari. Una ventana privada, una política de almacenamiento o borrar los datos del sitio pueden limitar la recuperación.
- Para probar en un emulador Android, instala una compilación local con `--dart-define=TOCO_USE_EMULATORS=true`. Genera un código desechable en la web local, sustituye `CODIGO_DE_PRUEBA` en el siguiente comando y ejecuta la prueba con la aplicación cerrada y abierta.

  ```powershell
  adb shell am start -W -a android.intent.action.VIEW -d "https://toco-aaae8.web.app/#invite=CODIGO_DE_PRUEBA" -n com.toco.intercambios/.MainActivity
  ```

El comando de Android envía el enlace directamente a la actividad instalada. Para probar que un toque desde otra aplicación abra Tocó, el dominio HTTPS debe servir `/.well-known/assetlinks.json` con el paquete `com.toco.intercambios` y la huella SHA-256 del certificado que firma el APK probado. El patrón `**/.*` de Hosting excluye esa carpeta y deberá ajustarse cuando se autorice publicar el archivo. Comprueba la asociación con `adb shell pm get-app-links com.toco.intercambios` y abre un enlace desde otra aplicación. [Guía oficial de Android App Links](https://developer.android.com/training/app-links/verify-applinks).

### Modelo y reglas

| Ruta | Contenido |
| --- | --- |
| `users/{uid}` | Perfil privado ya existente |
| `users/{uid}/memberships/{groupId}` | Índice personal de grupos |
| `groups/{groupId}` | Nombre, descripción, propietario y fechas |
| `groups/{groupId}/members/{uid}` | Nombre visible, rol y fecha de incorporación |
| `groups/{groupId}/exchanges/{exchangeId}` | Fecha, estado, nombre, descripción y centavos MXN opcionales |
| `inviteCodes/{code}` | Resolución puntual por código, con ID opaco, vencimiento y estado |
| `groups/{groupId}/invites/{code}` | Emisor, creación y constancia del canje para administradores |

El lote de creación escribe grupo, miembro propietario e índice. La incorporación consume el código y actualiza su directorio privado, crea miembro e índice en una transacción. Las reglas exigen correo verificado, comprueban el rol en el documento de miembro y niegan operaciones parciales. La autorización de un grupo siempre procede de su membresía real. El propietario puede administrar varios administradores, pero la transferencia de propiedad queda fuera de esta fase. Los identificadores de participantes futuros se modelarán por separado del UID de la cuenta.

El lanzador de la sección anterior ejecuta también las pruebas de la Fase 3.4. La suite solo acepta el proyecto aislado `demo-toco-reglas`.

## Fase 3.5-A y 3.5-A.1 en local

**Inicio → menú ⋮ → Personas a mi cargo** permite registrar y administrar perfiles de familiares, amistades u otras personas sin cuenta propia. **Mi perfil** reúne los datos y acciones de la cuenta principal. El menú también permite cerrar sesión y se puede cerrar al pulsar fuera o con Escape. El nombre es obligatorio y admite hasta 120 caracteres. La edad es opcional y, si se introduce, es un entero de 0 a 120 años. Solo el responsable del perfil, con correo verificado, puede consultar la edad, editar o desactivar el perfil y vincularlo a sus grupos.

| Ruta | Contenido |
| --- | --- |
| `users/{uid}/dependents/{dependentId}` | Perfil privado con responsable, nombre, edad opcional, estado y fechas. |
| `groups/{groupId}/linkedParticipants/{guardianUid}_{dependentId}` | Directorio de vínculos con identificadores, fecha de enlace y fecha de alta de la membresía del responsable. |
| `groups/{groupId}/linkedParticipants/{participantId}/details/profile` | Nombre visible y fecha del vínculo. La lectura requiere membresía del lector, perfil activo, nombre vigente y la misma membresía del responsable con la que se creó el vínculo. |

El directorio permite listar las referencias sin edad ni nombre. Firestore autoriza la ficha del nombre mediante lecturas puntuales. Crear un vínculo y su ficha es una operación atómica. Cambiar el nombre guarda primero el perfil privado y actualiza las fichas de los grupos vinculados. Si una actualización se interrumpe, la ficha anterior queda oculta y el responsable puede publicar el nombre vigente con el icono **Sincronizar vínculos** en **Grupos vinculados**. La desactivación del perfil o la salida del responsable del grupo revoca las lecturas posteriores de la ficha. Si el responsable regresa al grupo, debe vincular el perfil de nuevo. El detalle del grupo muestra ambas clases de perfil en **Integrantes** y consulta los cambios al abrirlo o pulsar el icono **Actualizar integrantes y grupo**.

### Prueba manual en Chrome

1. Deja Auth y Firestore Emulator activos y usa el Flutter Web local iniciado con `--dart-define=TOCO_USE_EMULATORS=true`. Si necesitas relanzar solo la aplicación, usa `flutter run -d chrome --web-hostname localhost --web-port 5000 --dart-define=TOCO_USE_EMULATORS=true`. Comprueba en la terminal del emulador que cargó las reglas actuales. Usa cuentas y grupos desechables para preservar los datos de prueba existentes.
2. Abre el menú ⋮ de Inicio. Comprueba que las tarjetas mantienen su posición y que el menú se cierra al pulsar fuera o con Escape. Entra en **Personas a mi cargo**, revisa el contador y vuelve con la flecha. Usa **Mi perfil** para comprobar que esa pantalla muestra los datos de la cuenta principal.
3. En **Personas a mi cargo → Agregar persona**, intenta guardar el nombre vacío y una edad como `-1` o `8.5`. Registra un nombre válido con la edad vacía. Pulsa el lápiz junto al nombre, añade una edad adulta y comprueba que se ve en el perfil privado.
4. En la tarjeta, entra en **Vincular a un grupo**. El propietario y los administradores vinculan sus propios perfiles directamente. Como integrante, envía la solicitud y pídele a un administrador que la autorice. Tras la vinculación, confirma que el nombre aparece en **Integrantes** y que la edad sigue en el perfil privado. Para recargar la lista, usa el icono **Actualizar integrantes y grupo**. Si el nombre sigue pendiente de publicación, usa **Sincronizar vínculos** desde el perfil a cargo.
5. En un grupo donde el responsable sea integrante, usa **Abandonar grupo**. Otro integrante debe dejar de ver el nombre al actualizar. Vuelve a entrar con una invitación nueva y verifica que el nombre reaparece solo tras volver a vincularlo.
6. En el menú de la tarjeta, elige **Desactivar perfil** y cancela el diálogo. Repite y confirma. La tarjeta debe indicar **Perfil desactivado**. Actualiza los grupos para comprobar que el nombre desapareció de sus listas. Repite la navegación en una ventana estrecha y con texto ampliado al 200 %.

Las operaciones permitidas y rechazadas por las reglas se comprueban con el lanzador aislado de `demo-toco-reglas` descrito arriba. Las listas de este bloque usan el directorio del grupo o el índice personal de membresías y no requieren índices compuestos.

## Bloques 3.5-B y 3.6 en local

Desde **Intercambios** o el detalle de un grupo, pulsa **Ver detalle**. Un administrador puede crear un borrador, modificar nombre, descripción, fecha de entrega y presupuesto, seleccionar participantes o cancelar con confirmación antes del sorteo. El presupuesto opcional se guarda en centavos de MXN. Un integrante puede consultar los intercambios y la lista vigente de participantes de su grupo.

- **Seleccionar participantes** lista cuentas integrantes y personas a cargo con vínculo vigente. Permite elegir una por una o seleccionar a todas. Si la lista cambia durante el guardado, se vuelve a consultar lo aplicado para poder reintentar.
- **Gustos y preferencias** se abre en la tarjeta del participante. La cuenta participante o la responsable puede guardar gustos, preferencias e ideas por intercambio. El límite es de 500 caracteres por campo. Un intercambio cancelado conserva el historial y permite consultar las notas propias como solo lectura mientras el registro siga vigente.

| Ruta relativa a `groups/{groupId}/exchanges/{exchangeId}` | Datos |
| --- | --- |
| Documento del intercambio | Metadatos existentes, presupuesto opcional y estado de cancelación. |
| `participants/{participantId}` | Identificador determinista por tipo y origen, UID responsable, fecha de la membresía o vínculo y fecha de registro. El nombre se consulta en el origen vigente. |
| `participants/{participantId}/private/preferences` | Tres campos de texto privados con la fecha del registro al que pertenecen. |

Cada alta de participante se valida por separado en Firestore para mantener la selección múltiple dentro de los límites de lecturas de reglas. Una interrupción puede dejar cambios ya aplicados. El reintento parte de la selección guardada. Un registro con membresía o vínculo anterior ya no cuenta en la lista vigente. Al volver a inscribir a la misma persona, la nueva fecha de registro evita que la interfaz reutilice preferencias anteriores. Cualquier acceso futuro del destinatario de un sorteo deberá comprobar su asignación y que las preferencias correspondan al registro vigente.

## Bloques 3.7 y 3.8 en local

En **Detalle del intercambio → Restricciones**, el propietario y los administradores pueden consultar quién no puede regalarle a quién. Antes del sorteo pueden agregar, editar y eliminar restricciones. **Aplicar en ambos sentidos** guarda ambas direcciones en una operación atómica. Cada documento de `groups/{groupId}/exchanges/{exchangeId}/restrictions/{restrictionId}` contiene los dos identificadores y la fecha de creación. La clave deriva de ambos identificadores en orden y escapa el delimitador. Las reglas validan la inscripción, la membresía y el estado activo de los perfiles al escribir. Los intercambios sorteados conservan sus restricciones en modo de solo lectura.

Cuando el servicio de sorteo está deshabilitado, **Realizar sorteo** permite simular la configuración. Flutter comprueba la existencia de una asignación de 2 a 100 personas mediante un emparejamiento bipartito. Vuelve a leer la configuración antes y después de la comprobación. El resultado visible indica únicamente la viabilidad. La selección y publicación definitivas corresponden al servidor.

## Bloque 3.9 en local

Desde la raíz del repositorio, con Java, Firebase CLI y Node.js 22 disponibles en `PATH`, ejecuta estos comandos de PowerShell. Usa la terminal que corresponde a tu entorno manual y verifica que sus puertos estén libres antes de iniciar otra instancia.

```powershell
node --version
npm.cmd --prefix functions ci
npm.cmd --prefix functions run build
firebase.cmd emulators:start --project toco-aaae8 --only auth,firestore,functions
```

Si el entorno manual se inicia normalmente con un respaldo, usa el mismo directorio en `--import`. Functions atiende en `127.0.0.1:5001`. Auth y Firestore conservan los puertos `9099` y `8080`. En otra terminal, inicia la aplicación.

```powershell
flutter run -d chrome --web-hostname localhost --web-port 5000 --dart-define=TOCO_USE_EMULATORS=true
```

- En un intercambio en preparación, usa **Realizar sorteo**. La función valida la cuenta, el rol, las inscripciones vigentes y las restricciones. Genera una asignación de 2 a 100 participantes con aleatoriedad criptográfica y guarda cada documento privado en `assignments/{giverId}` junto con el estado `drawn` en una transacción. Las llamadas repetidas devuelven el estado confirmado. El cliente recibe únicamente el estado. [Transacciones de Firestore](https://firebase.google.com/docs/firestore/transaction-data-contention)
- **Papelitos secretos** presenta un papelito por cada inscripción propia o a cargo con autorización vigente. **Abrir mi papelito** solicita el resultado. **Ver sus gustos** vuelve a validar el acceso y consulta el consentimiento vigente.
- **¿Quién le dará a quién?** está disponible para el propietario y para los administradores a quienes el propietario haya otorgado permiso explícito. Con la sesión autenticada, la lista devuelve solo los nombres de quienes regalan. Cada ojo consulta únicamente el destinatario de la fila seleccionada.
- Las reglas bloquean en forma directa todas las lecturas, consultas y escrituras de asignaciones desde los SDK de cliente. Las funciones solo operan con Auth y Firestore en emuladores de la misma máquina. La aplicación conecta esas funciones al iniciarse con `TOCO_USE_EMULATORS=true`.

Las pruebas de integración usan el mismo aislamiento descrito arriba y reservan además el puerto `15001` para Functions. Ejecuta las dos suites en turnos porque comparten los puertos aislados.

```powershell
npm.cmd --prefix functions test
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1 -Backend
```

Para publicar el sorteo, el Bloque 3.10 debe revisar la habilitación fuera del emulador, la cuenta de servicio y sus permisos, los proveedores de autenticación y las compilaciones de distribución. Desplegar Cloud Functions requiere autorización para el plan Blaze. [Planes de Firebase](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans) · [Cloud Functions y facturación](https://firebase.google.com/docs/functions/faq-and-troubleshooting)

## Bloque 3.9.1-C en local

El nombre de la cuenta se edita mediante el flujo de Firebase Auth existente. El nombre, la edad opcional y el estado de una persona a cargo mantienen su documento original. Los datos de perfil adicionales se guardan en `users/{uid}/personal/gifts` o `users/{uid}/dependents/{id}/personal/gifts`. Cada documento incluye `values`, la lista explícita `shared` y `updatedAt`. La ausencia del documento equivale a un perfil sin completar y sin campos compartidos.

Las reglas permiten obtener el documento privado solo a la cuenta verificada correspondiente. Los integrantes y administradores del grupo acceden a los nombres y roles del directorio existente. La edad de una persona a cargo sigue en su documento original y su responsable puede autorizarla para la persona que le regala.

Las notas por intercambio conservan su ruta `participants/{participantId}/private/preferences`. Un campo ausente usa el perfil general cuando este lo autoriza. Un campo privado o explícitamente vacío impide la herencia para ese campo. Las notas de versiones anteriores conservan su comportamiento original hasta que el titular actualice sus permisos. Antes y después del sorteo, el titular o responsable vigente puede editar sus preferencias o su consentimiento. Los cambios aparecen en las nuevas consultas autorizadas del resultado.

## Bloque 3.9.1-E.1 en local

El propietario puede designar o retirar administradores y autorizar individualmente la consulta de asignaciones desde el menú de cada integrante con cuenta. Cloud Functions actualiza roles, concesiones y el historial en una transacción. Una concesión en `groups/{groupId}/drawGrants/{uid}` se vincula a la fecha de ingreso de esa membresía. Una degradación o salida elimina el permiso ordenadamente. `groupAccessEvents` registra quién hizo el cambio, sobre qué cuenta, la acción, la fecha y si afectó la consulta.

Los administradores previos conservan su rol y empiezan sin concesión individual. Los intercambios, inscripciones, asignaciones y restricciones previas reutilizan las mismas rutas. Para pruebas manuales, inicia Auth, Firestore y Functions con la configuración local de este repositorio y abre la aplicación con `TOCO_USE_EMULATORS=true`. Carga el código actualizado de las funciones y las reglas juntos.

La consulta administrativa exige una sesión activa y comprueba membresía y concesión en cada operación. Una solicitud obtiene un solo destinatario. La pantalla lo oculta al cambiar de fila, salir, perder el foco o recibir una revocación. La auditoría registra cuenta, intercambio y fecha.

`getMyDrawResult` verifica la asignación y los vínculos vigentes antes de combinar las preferencias. Con `includeProfile: true` entrega los campos expresamente compartidos para la revelación personal. La foto de Google se usa en la vista personal cuando se elige ese avatar y la URL tiene un origen admitido. Durante la revelación, la otra cuenta recibe iniciales en ese caso. La carga de fotos propias queda pendiente de un almacenamiento privado con límites de tamaño y autorización por objeto. No se guardan fotos ni Base64 en Firestore.

## Bloque 3.9.1-E.2 en local

- **En preparación** agrupa los estados guardados `draft`, `open` y `closed`. **Sorteado** incluye `drawn` y `finished`. No se reescriben documentos anteriores. `checkDraw` comprueba la existencia de una asignación antes de animar, y `finalizeDraw` vuelve a validar todo en la transacción que publica el sorteo.
- **Gustos compartidos** se consulta desde el participante. El servidor verifica el rol administrativo y la inscripción vigente. Une preferencias generales y específicas respetando la privacidad, el consentimiento y los campos explícitamente vacíos. Las notas específicas antiguas sin lista explícita de visibilidad mantienen su acceso personal y quedan privadas en esta nueva vista administrativa. Las decisiones nuevas de privacidad se registran en `visibilitySet`.
- **Eliminar intercambio** se autoriza al propietario y a administradores con membresía vigente. Una transacción crea un registro de limpieza en `exchangeDeletions` y bloquea nuevas escrituras en el intercambio. La función elimina sus subcolecciones, notificaciones y recibos. Si la limpieza se interrumpe, el propietario o un administrador puede abrir el detalle desde Mis intercambios y reanudarla, incluso al volver a abrir Tocó. El registro evita reutilizar el mismo identificador. Un reintento de un intercambio ya eliminado devuelve un estado exitoso.
- Para gestionar errores de autenticación, la app renueva el token como máximo una vez tras un rechazo que precede a la ejecución. Las denegaciones de permiso, sesiones revocadas y fallos de red se muestran con mensajes distintos. Una respuesta ambigua de red no dispara automáticamente otra operación.
- La consulta administrativa usa la sesión activa. Quitar la reautenticación de esta pantalla reduce la protección frente al acceso físico a un dispositivo con la sesión abierta. Las comprobaciones del servidor y la revocación siguen vigentes.

Para la revisión local, usa el SDK de Node 22 ya configurado y ejecuta `npm.cmd --prefix functions run build`. Con Auth, Firestore y Functions locales disponibles, abre Tocó con `flutter run -d chrome --dart-define=TOCO_USE_EMULATORS=true`. Si no hay emuladores activos, puedes iniciarlos con `firebase emulators:start --only auth,firestore,functions --project toco-aaae8`. Las pruebas automatizadas usan el lanzador aislado en `test/emulator` y el proyecto `demo-toco-reglas`.

## Fase 3.10.2

### Compilar y validar en local

Usa `--dart-define=TOCO_ENV=local` con el conjunto de emuladores correspondiente. El valor anterior `--dart-define=TOCO_USE_EMULATORS=true` sigue habilitando el entorno local. El modo de producción requiere `--dart-define=TOCO_ENV=production`. Una configuración ausente o combinada se rechaza antes del arranque de Firebase.

Desde la raíz, con Node 22, Java, Firebase CLI y Flutter disponibles:

```powershell
flutter run -d chrome --web-hostname localhost --web-port 5000 --dart-define=TOCO_ENV=local
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1 -Backend
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1 -Notifications
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1 -Registration
node --test billing-control/policy.test.cjs
```

El lanzador compila a una carpeta temporal, usa `demo-toco-reglas` y habilita el registro bloqueante solo para `-Registration`. Las versiones de correo y Google del emulador ejercitan el endpoint de Auth y `beforeUserCreated`. El OAuth, el correo real, App Check, IAM y el límite de siete segundos de Identity Platform deberán verificarse en un entorno autorizado. El modo manual ordinario conserva sus altas de prueba. El punto de entrada de producción y la lista de exclusión de Firebase omiten el reloj de pruebas.

En un clon limpio, instala las dependencias de Functions con `npm ci --prefix functions` usando Node 22. La configuración de Firebase compila TypeScript antes de un despliegue autorizado. [TypeScript en Firebase Functions](https://firebase.google.com/docs/functions/typescript)

### Preparación para publicar, pendiente de autorización

1. Verifica el inventario, habilita las APIs autorizadas y prepara la configuración `functions/.env.toco-aaae8` a partir de `functions/production.env.example`. El backend exige el proyecto `toco-aaae8` y `TOCO_ENV=production`. Firestore está en `northamerica-south1`. Las Functions y el cliente callable apuntan a `us-central1`. El CLI obtiene la región del trigger de la base cuando se omite `eventTrigger.region`. En el despliegue autorizado confirma que el trigger de Eventarc quede en México y su destino en Iowa. La prueba local no valida la conexión entre regiones. Revisa la latencia y la transferencia entre ambas ubicaciones. [Regiones de Firebase Functions](https://firebase.google.com/docs/functions/locations) · [Eventarc y Firestore](https://docs.cloud.google.com/eventarc/standard/docs/run/route-trigger-cloud-firestore)
2. Mantén cerrada la creación pública de cuentas durante el aprovisionamiento. Identity Platform y el registro de la función bloqueante `admitNewAccount` son requisitos para publicar. En la fase autorizada, mantén `client.permissions.disabledUserSignup=true` en la configuración del proyecto de Identity Platform mientras instalas la función y preparas la primera cuenta con permisos IAM. Verifica que la configuración de Identity Platform apunte `beforeCreate` a `admitNewAccount`. Conserva deshabilitados los proveedores fuera de alcance, incluido anónimo. Prueba altas sin preparación directamente en la API de Auth y valida correo y Google con una invitación válida en un entorno independiente. Una vez instalada y verificada la función, restablece `disabledUserSignup=false` mientras el registro de Tocó sigue suspendido, prueba el rechazo directo y habilita el registro privado desde el panel. App Check ayuda a contener automatizaciones. La función bloqueante impide guardar nuevas cuentas que no tengan una invitación preparada. [Configuración de Identity Platform](https://docs.cloud.google.com/identity-platform/docs/reference/rest/v2/Config) · [Eventos bloqueantes oficiales](https://firebase.google.com/docs/auth/extend-with-blocking-functions?gen=2nd) · [Límites de Auth](https://firebase.google.com/docs/auth/limits)
3. Prepara la primera cuenta con un operador IAM, mediante Firebase Admin SDK o administración de Auth, con el correo real de su titular. Confirma la identidad y el control del correo antes de aceptar la verificación. Con una sesión ADC de operador autorizada y el UID ya activo y verificado, ejecuta desde la raíz, exclusivamente en la fase de publicación:

   ```powershell
   $env:GOOGLE_CLOUD_PROJECT = 'toco-aaae8'
   $env:TOCO_PROVISION_CONFIRM = 'toco-aaae8'
   $uidInicial = Read-Host 'UID verificado de Auth'
   node .\functions\tools\bootstrap-production.cjs --initialize $uidInicial
   Remove-Item Env:TOCO_PROVISION_CONFIRM
   ```

   La operación registra el primer rol y un censo de **todas las cuentas de Auth** con máximo 50 y altas suspendidas. Habilita las altas desde la pestaña Límites cuando el bloqueo esté instalado y verificado. Para conciliar después de eliminaciones de cuentas o fallos posteriores a la admisión, suspende las altas y espera un minuto. Usa el mismo procedimiento con `--reconcile`, confirma el censo y reabre desde el panel. Las personas a cargo mantienen sus propios perfiles y quedan fuera del censo. El control de titular del código se mantiene hasta su canje o vencimiento. Una cuenta que haya verificado su correo después del vencimiento puede aceptar un código nuevo con su sesión existente.
4. Prepara App Check primero en observación con `TOCO_ENABLE_APP_CHECK=true` y, en web, `TOCO_RECAPTCHA_SITE_KEY`. Para Android, vincula el proyecto a Play Integrity según la guía de Google y registra la huella de la **firma definitiva**. Para distribución exclusivamente externa, Google indica dejar `PLAY_RECOGNIZED` y `LICENSED` como no obligatorios y exigir integridad del dispositivo. Mantén `TOCO_ENFORCE_APP_CHECK=false` en Functions hasta validar Chrome, Safari, PWA y el APK firmado. El estado actual conserva App Check sin activación automática. El nivel gratuito documentado de Identity Platform para correo y redes sociales cubre hasta 50,000 MAU en Blaze. La función bloqueante, prevalidación, transacciones y TTL tienen su propio consumo. reCAPTCHA Enterprise tiene 10,000 evaluaciones gratuitas por mes. [Identidad](https://cloud.google.com/identity-platform/pricing) · [App Check](https://firebase.google.com/docs/app-check) · [APK externo](https://firebase.google.com/docs/app-check/android/play-integrity-provider)
5. Cuando el despliegue de Functions genere su repositorio en Iowa, prepara la limpieza con `firebase functions:artifacts:setpolicy --project toco-aaae8 --location us-central1 --days 7`. Verifica las imágenes y la política antes de aplicarla. Mantén la retención operativa de logs y registra solo las categorías de error. La tarea horaria sigue consumiendo consultas aun con los avisos en reposo. [Limpieza de imágenes](https://firebase.google.com/docs/functions/manage-functions#clean_up_deployment_artifacts)
6. El control económico va en un **proyecto de control separado**. Sigue [el procedimiento del control](billing-control/README.md) para presupuesto, IAM, tópico, suscripción y verificación del corte. Usar el mismo proyecto que Tocó haría que el receptor dependa del producto al que debe desconectar.

### APK y web

- Android conserva el identificador `com.toco.intercambios`. El APK **firmado** se distribuye por WhatsApp. Conserva la misma clave y aumenta `versionCode` a través de la versión de Flutter para futuras actualizaciones. En la fase de firma, crea `android/key.properties` con `storeFile`, `storePassword`, `keyAlias` y `keyPassword`. El archivo y el almacén quedan excluidos de Git. Construcción futura `flutter build apk --release --dart-define=TOCO_ENV=production`. Activa `TOCO_ENABLE_ANDROID_PUSH` solo al validar el transporte real.
- iPhone y computadora usan Firebase Hosting. Genera el sitio con `flutter build web --no-wasm-dry-run --dart-define=TOCO_ENV=production`. La configuración excluye `*.apk` de Hosting. No se generó la clave privada de firma en esta fase.

### Comparación de consultas

Con dos grupos de 30 intercambios cada uno, Inicio pasa de leer 60 documentos de intercambio a un máximo de 6 al abrirse. La primera ventana del historial carga 13 por grupo y muestra 12 resultados globales. En el detalle de un grupo carga hasta 13 y muestra 12. «Cargar más» amplía la ventana en bloques de 12. Esta estrategia conserva en vivo las filas cargadas y deja que una fecha o estado actualizado vuelva a ordenarlas. Abrir la campana mantiene una sola suscripción de aplicación. Son conteos de documentos solicitados por consulta, previos al caché, a los índices y a las lecturas de reglas. Cada operación permitida con cuota agrega una lectura y una escritura condicional de su contador. La contención puede requerir lecturas adicionales. Si los grupos tienen pocos intercambios, el ahorro de lecturas es menor.

| Aperturas de Inicio con ese ejemplo | Documentos antes | Documentos después |
| ---: | ---: | ---: |
| 33, una por integrante | 1,980 | Hasta 198 |
| 99, tres por integrante | 5,940 | Hasta 594 |
| 330, diez por integrante | 19,800 | Hasta 1,980 |

## Fase 3.9.3 en local

Firestore conserva la campana en `users/{uid}/notifications` y los recibos en `notificationReads`. Las operaciones guardan avisos personales o un evento de grupo junto a la escritura de negocio. Functions reparte estos últimos por páginas usando las membresías vigentes. Las invitaciones dirigidas se envían desde **Invitaciones → Invitar a una cuenta de Tocó**, vencen en 24 horas y se aceptan con la misma cuenta verificada. Los enlaces y códigos abiertos siguen su flujo habitual.

El reloj programado usa `America/Mexico_City` y se ejecuta cada hora. Solo consulta intercambios programados para el intervalo correspondiente. El estado, la fecha, las asignaciones finalizadas y la elegibilidad se comprueban en la transacción de cada recordatorio. Un cambio de fecha se refleja en la siguiente consulta. Se genera un aviso por cuenta y evento. Una hora omitida queda sin recordatorio retroactivo.

Los cambios del papelito se comparan dentro de la hora de historial que Firestore permite consultar con precisión. La comparación aplica la misma proyección que el resultado personal, antes y después del cambio. Un mismo papelito agrupa cambios durante cinco minutos. La ventana, la cola y los mensajes no contienen el nombre ni las preferencias de la persona asignada. El cliente revalida la sesión y el servidor verifica de nuevo el destino antes de mostrar el papelito.

`manageNotifications` asocia cada instalación a una cuenta activa y verificada. Android guarda localmente una vinculación aleatoria que comprueba antes de mostrar o abrir cada aviso. Firestore conserva en colecciones privadas las preferencias, el registro de dispositivos y una cola por dispositivo. La entrega se intenta hasta tres veces durante 24 horas. El identificador estable mantiene un único aviso visible durante reintentos. Si Android restringe la entrega, la campana interna sigue disponible.

### Validación aislada

Desde la raíz, con Node 22, Java y el CLI de Firebase en `PATH`:

```powershell
Set-Location -LiteralPath 'C:\Proyectos\intercambio_navideno'
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1 -Notifications
```

El lanzador copia reglas e índices y compila en `.dart_tool` antes de iniciar el proyecto `demo-toco-reglas`. Auth usa 19099, Firestore 18080, Functions 15001 y Eventarc 19299. El reloj controlado solo responde a una cuenta global activa de este conjunto aislado. `fakePushReceipts` registra las entregas simuladas sin guardar tokens. El entorno manual `toco-aaae8` queda fuera de esta suite.

Para revisar manualmente la campana en un **entorno desechable** que ya tenga cargada esta compilación, abre dos sesiones de Chrome con cuentas ficticias. Crea un intercambio desde una cuenta administradora y confirma que la otra recibe el aviso en tiempo real. Haz un sorteo, cambia un gusto compartido y comprueba que solo la cuenta autorizada recibe la novedad y puede abrir su papelito. Cambia un dato privado y comprueba que la campana conserva su estado. En Android, con la misma configuración local y permiso concedido, abre **Perfil → Notificaciones** para comprobar los interruptores. En web solo aparece la campana.

### Requisitos pendientes para habilitar producción

- Aprobar la publicación y habilitar el plan y APIs necesarios para Firebase Functions v2, Eventarc, Cloud Scheduler y Firebase Cloud Messaging HTTP v1. El proyecto se mantiene en Spark durante esta fase.
- Preparar la cuenta de servicio de las funciones con acceso a Firestore, consulta de usuarios de Auth y envío por FCM. Configurar los permisos de invocación del Scheduler mediante su identidad administrada e instalar los índices y las políticas TTL del repositorio.
- Habilitar la configuración de producción de la aplicación en la fase de publicación. Establecer `TOCO_NOTIFICATIONS_ENABLED=true` en Functions y compilar Android con `--dart-define=TOCO_ENABLE_ANDROID_PUSH=true` sin `TOCO_USE_EMULATORS`. Los datos locales y las credenciales de prueba no deben migrarse.
- Confirmar con un Android autorizado la recepción real con la aplicación en primer plano, en segundo plano y cerrada. Android deja de entregar mensajes cuando el usuario fuerza la detención de la aplicación hasta que vuelve a abrirla. Revisar el permiso, los tres canales, la navegación y la desvinculación al cerrar sesión.

FCM no tiene un cargo propio de envío. Los costos dependen de lecturas, escrituras, almacenamiento, eliminaciones TTL, ejecuciones de Functions, Eventarc y el trabajo único de Cloud Scheduler. Ver [precios de Firebase](https://firebase.google.com/pricing) y [funciones programadas](https://firebase.google.com/docs/functions/schedule-functions).

## Fase 3.9.2.1 en local

- **Solicitudes** e **Historial** muestran identidades resueltas por el servidor. El panel obtiene el correo de Authentication y usa el nombre del perfil o el registrado en Authentication. Si la cuenta desaparece, mantiene el registro administrativo y muestra su identificador solo en el apartado técnico.
- En **Usuarios → Administrar permisos y límites**, cada campo vacío hereda el valor general. Guardar los límites conserva la autorización. Cambiar la autorización tiene su propio botón de guardado y confirmación. Los cambios individuales se registran con sus valores anteriores y nuevos.
- Los límites personalizados viven en `platformAccess/{uid}.limits`. Los cupos de intercambios activos y participantes se calculan con los valores efectivos del propietario, incluso si actúa un administrador delegado. **Consultar uso por grupo** muestra el total de intercambios activos por grupo y la ocupación de hasta tres intercambios próximos por grupo.

Con tu conjunto manual activo, entra con la cuenta de superadministración que ya registraste. Conserva la solicitud pendiente de Tutor Prueba para revisar el nombre, correo, estado y separación de la primera tarjeta. Para probar los permisos y cupos usa otra cuenta de pruebas y compara su estado antes y después de guardar cada sección.

Para cargar las funciones actualizadas en ese entorno, ejecuta personalmente el siguiente comando desde la raíz.

```powershell
Set-Location -LiteralPath 'C:\Proyectos\intercambio_navideno'
npm.cmd --prefix functions run build
```

Functions Emulator observa los archivos compilados y vuelve a cargar las funciones. Comprueba el mensaje `Loaded functions definitions from source` en su terminal. Auth y Firestore pueden seguir activos con sus datos. En la terminal de Flutter, presiona **R mayúscula** para cargar las pantallas nuevas. Si Flutter está cerrado, inicia solo el cliente.

```powershell
flutter run -d chrome --web-hostname localhost --web-port 5000 --dart-define=TOCO_USE_EMULATORS=true
```

El lanzador de regresión con `-Backend` compila en su carpeta temporal y conserva los archivos observados por los emuladores manuales.

## Fase 3.9.2 en local

- `platformAdmins/{uid}` registra el rol global. `platformAccess/{uid}` guarda el modo de creación vigente y el estado de la última solicitud. La ausencia de esos documentos equivale a una cuenta sin rol global y sin permiso de crear grupos.
- `managePlatform` valida la sesión y el rol vigente para gestionar solicitudes, autorizaciones, límites, estadísticas y auditoría. `platformRequests` y `platformAudit` se consultan mediante páginas del servidor. El acceso a grupos, preferencias y sorteos conserva sus propias comprobaciones.
- `manageResources` crea grupos y guarda las operaciones que afectan cupos. La creación escribe grupo, propietario e índice de membresía junto con el consumo del permiso de un solo uso. Los cupos de propietario, intercambio y participantes se comprueban en transacciones. Para contar intercambios activos se usa el día civil de Ciudad de México y las fechas de entrega se almacenan como fechas de calendario en UTC.
- El panel usa agregaciones de Firestore y páginas de 15 cuentas, solicitudes o acciones. La búsqueda usa prefijos de nombre o correo tal como se guardaron. El indicador de usuarios cuenta los perfiles registrados en Tocó. Las solicitudes tienen un minuto entre envíos y 24 horas de espera tras un rechazo. Las modificaciones administrativas tienen un segundo de separación por operador.
- La campana usa el mismo buzón privado para avisos de creación de grupos. No se agrega mensajería externa. Los límites funcionales complementan las cuotas de Firebase.

### Alta inicial en el entorno manual

Con los emuladores manuales de `toco-aaae8` en ejecución, abre `http://127.0.0.1:4000/auth` y copia el **UID** de `admin@toco.example`. La cuenta debe estar activa, tener el correo verificado y contar con su perfil en Firestore. Desde PowerShell ejecuta el chequeo de solo lectura.

```powershell
Set-Location -LiteralPath 'C:\Proyectos\intercambio_navideno'
$env:GCLOUD_PROJECT = 'toco-aaae8'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080'
node .\functions\tools\bootstrap-superadmin.cjs toco-aaae8 --check
```

Si el chequeo termina correctamente, ejecuta el alta en la misma terminal.

```powershell
$tocoAdminUid = Read-Host 'UID de admin@toco.example en Authentication Emulator'
node .\functions\tools\bootstrap-superadmin.cjs toco-aaae8 $tocoAdminUid
```

El script vuelve a verificar el Hub del proyecto, la coincidencia de puertos y la respuesta de Auth y Firestore antes de consultar la cuenta. Si el Hub anuncia Functions para `toco-aaae8`, también comprueba que esté registrado en `127.0.0.1:5001`. El alta solo usa servicios locales. Repetirla para el mismo UID conserva el rol y el historial sin duplicarlos. Si el Hub no está disponible, el comando falla sin abrir una transacción.

### Alta inicial en un proyecto demo

Los proyectos con prefijo `demo-` siguen admitidos. Ejecuta estos comandos desde la raíz con los emuladores demo activos en sus puertos independientes y usa el UID de una cuenta verificada con perfil registrado en ese entorno.

```powershell
$env:GCLOUD_PROJECT = 'demo-toco-reglas'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:19099'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:18080'
node .\functions\tools\bootstrap-superadmin.cjs demo-toco-reglas UID_DE_LA_CUENTA_DE_PRUEBA
```

Las reglas, los índices, el backend y el cliente están preparados para probarse juntos en local. La configuración del primer rol en producción, la habilitación de funciones y la publicación requieren una fase posterior.

## Bloque 3.9.1-E.3 en local

- **Mis intercambios** y el detalle usan los mismos accesos compactos. La consulta inicial devuelve solo los perfiles que la cuenta puede representar. Los destinatarios aparecen al abrir el papelito. La lista de participantes muestra una consulta de gustos uniforme para administradores. La edición de los gustos propios se mantiene aparte.
- **Eliminar intercambio** se ejecuta desde el detalle. Una limpieza pendiente se abre desde Mis intercambios y se reanuda en el detalle con el mismo registro de eliminación.
- Si Firestore devuelve una respuesta incierta después de que se preparó una escritura de restricciones, Tocó vuelve a leer del servidor. Una lista que coincide con el cambio confirma el resultado. Si sigue incierto, se pide actualizar la lista antes de repetir la operación. Una decisión explícita de Firestore se muestra como tal.
- La primera captura de un valor válido activa compartir si el usuario todavía puede decidirlo automáticamente. `shared` indica qué campos pueden divulgarse y `visibilitySet` conserva las decisiones explícitas. Las edades de personas a cargo siguen en su documento privado. Su consentimiento se guarda aparte y en la misma operación al actualizar la edad. En perfiles antiguos sin historial de visibilidad, los campos sin autorización previa conservan su privacidad.

## Bloque 3.9.1-D en local

- **Personas a mi cargo → Vincular a un grupo** muestra el estado por grupo. Un integrante puede pedir autorización para su propio perfil activo. Un propietario o administrador lo vincula directamente. **Consultar solicitudes** muestra el historial, incluidos los motivos de rechazo.
- **Detalle del grupo → Vincular persona** abre los perfiles propios para ese grupo. Los administradores pueden abrir **Solicitudes pendientes** y autorizar o rechazar, con un motivo de rechazo opcional. La primera resolución válida prevalece.
- El servidor permite recordar una solicitud después de 24 horas desde su creación o último recordatorio. También aplica 24 horas después de un rechazo para solicitar de nuevo. Una solicitud cancelada permite empezar otra. El servidor verifica el intervalo aunque el reloj del dispositivo indique una hora diferente.
- Una baja del perfil o un cambio de membresía impide aceptar solicitudes de la membresía anterior. Al intentar resolver una solicitud cuya elegibilidad se perdió, queda como cancelada y se conserva el historial. Una solicitud antigua todavía puede figurar en el contador hasta que se procese. Los vínculos anteriores vigentes conservan sus identificadores y fechas.
- **Inicio → Notificaciones** muestra eventos en tiempo real. Los propietarios y administradores reciben las solicitudes, recordatorios y cancelaciones de sus grupos. El responsable recibe la resolución. Leer un evento únicamente actualiza el recibo personal. El resumen del intercambio cuenta las solicitudes pendientes del grupo aparte de sus participantes inscritos.

| Ruta | Finalidad |
| --- | --- |
| `groups/{groupId}/joinRequests/{requestId}` | Historial, reloj del servidor, membresía de origen y resolución. Legible por el responsable en el grupo y por sus administradores. |
| `groups/{groupId}/joinRequestSlots/{guardianUid}_{dependentId}` | Referencia a la solicitud más reciente para serializar altas y recordatorios. Acceso exclusivo del servidor. |
| `groups/{groupId}/joinEvents/{eventId}` | Eventos compartidos entre los administradores con rol vigente. |
| `users/{uid}/notifications/{eventId}` | Resultado privado del responsable. |
| `users/{uid}/notificationReads/{eventId}` | Recibo privado con fecha de lectura. |

`manageInclusion` usa Firebase Auth verificado y una transacción de Firestore para escribir el vínculo, el nombre publicado, el estado y su evento. Las reglas reservan las altas de vínculos al servidor y permiten al responsable sincronizar el nombre de un vínculo vigente. Las consultas usan filtros simples y conservan los índices existentes. [Transacciones de Firestore](https://firebase.google.com/docs/firestore/transaction-data-contention)

La función corre solo con los emuladores. Para probarla junto con las reglas usa `powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1 -Backend`. La publicación requiere autorizar el plan Blaze, habilitar una configuración de producción revisada para las funciones y publicar las reglas junto con la aplicación. [Guía de Cloud Functions](https://firebase.google.com/docs/functions/get-started)

## Bloque 3.9.1-E en local

El emparejamiento anterior variaba el orden de búsqueda. Si ambos órdenes se idealizan como uniformes e independientes en un grupo de cuatro personas sin restricciones adicionales, las 31 104 combinaciones de órdenes producen cada emparejamiento de dos parejas en 2 720 casos y cada ciclo de cuatro en 3 824 casos. Las nueve asignaciones deberían tener la misma probabilidad.

El servidor comprueba la viabilidad sobre un grafo bipartito que excluye autoasignaciones y restricciones explícitas. Cada asignación permitida representa una biyección completa, con una entrega y una recepción por persona. El rol, el orden de registro y las relaciones familiares quedan fuera de esta representación.

- **De 2 a 16 participantes.** Se cuentan las continuaciones posibles según los destinatarios ya usados. Una selección uniforme entre los rangos enteros y la resta de los tamaños de cada rama recorren todas las asignaciones válidas exactamente una vez. La tabla tiene hasta 65 536 entradas y los conteos son enteros exactos porque el máximo, 16!, cabe en el rango admitido por `crypto.randomInt`. [Node.js crypto.randomInt](https://nodejs.org/api/crypto.html#cryptorandomintmin-max-callback)
- **De 17 a 100 participantes.** Fisher–Yates, con elecciones acotadas de `crypto.randomInt`, genera cada permutación con probabilidad 1/n!. Se acepta la primera que cumple las restricciones. Para m asignaciones válidas, cada una tiene probabilidad 1/m condicionada a que alguno de los 12 000 intentos termine con éxito. Todos tienen el mismo factor geométrico por los intentos previos rechazados. El agotamiento deja el intercambio cerrado y sin escrituras.
- **Restricciones densas.** La comprobación distingue un grafo sin emparejamiento completo de uno que sí tiene solución pero agota el muestreo. Un grafo grande con pocas asignaciones válidas puede agotar los intentos de forma repetida. Revisar restricciones opcionales cambia el conjunto de resultados posibles. Para preservar las restricciones, una ampliación futura puede descomponer el grafo en componentes independientes y contar exactamente en cada componente pequeña. Contar emparejamientos perfectos bipartitos en general es #P-completo. [Valiant, The Complexity of Computing the Permanent](https://www.math.cmu.edu/~af1p/Teaching/MCC17/Papers/permanent.pdf)

El resultado del muestreo se reutiliza cuando Firestore reintenta la misma configuración. Una única transacción confirma el estado, las asignaciones privadas y un aviso por cuenta inscrita o responsable. El aviso lleva el grupo y el intercambio. El nombre asignado se obtiene únicamente por el flujo personal autorizado. `getMyDrawGifts` devuelve los identificadores y nombres de las inscripciones propias todavía vigentes. [Transacciones de Firestore](https://firebase.google.com/docs/firestore/transaction-data-contention)

Para repetir solo la suite de uniformidad tras compilar el backend, usa `node --test functions/test/matching.test.cjs`. La enumeración de tamaños pequeños verifica la correspondencia entre rangos y asignaciones. Los 36 000 ensayos de frecuencia usan semillas fijas para detectar regresiones reproducibles. La garantía de uniformidad procede del conteo y del muestreo condicionado descritos arriba.

## Arquitectura

- `lib/app/` contiene la composición, configuración, tema y punto de entrada de navegación.
- `lib/core/services/` contiene el arranque de Firebase. La aplicación recibe una función de inicialización y una fábrica del controlador de sesión para poder probar ambos flujos con repositorios simulados.
- `lib/shared/widgets/` aloja componentes reutilizables de presentación.
- `lib/features/startup/` contiene la pantalla inicial. Coordina la bienvenida y el arranque de Firebase antes de abrir el flujo de autenticación.

- `lib/features/auth/` contiene los formularios, el controlador de sesión, los servicios y los repositorios. `lib/features/home/` contiene el dashboard y el perfil de las cuentas verificadas.

Los módulos de grupos, intercambios e invitaciones están en sus carpetas de funcionalidades. Los próximos módulos serán participantes, preferencias, restricciones, sorteos y administración. Cada módulo incorporará sus pantallas en `presentation/`, los modelos en `domain/models/` y los contratos de repositorio en `domain/repositories/` cuando los necesite. Las implementaciones en `data/` encapsularán los SDK. Los servicios compartidos permanecen en `core/services/`. Los archivos de modelos y repositorios se introducirán con su primer uso.

Un futuro `participantId` será independiente del UID de Firebase Auth. Una cuenta podrá administrar varios participantes, incluidos menores sin cuenta. El modelo deberá representar la relación de gestión explícitamente, con alcance por grupo y permisos verificables. Los intercambios, preferencias, restricciones y asignaciones referenciarán `participantId`; el UID identifica a quien ejerce el permiso. La gestión de participantes se incorporará con sus módulos.

La interfaz usa el paquete oficial de Material (`material_ui`). El registro de plugins web generado por Flutter necesita `flutter_web_plugins`.

## Identidad

Los PNG oficiales de `assets/images/` se conservan. Android incluye iconos de lanzador por densidad y un icono adaptativo con fondo blanco y el arte centrado dentro de su zona segura. Web incluye favicon de 16 y 32 px, iconos de 192 y 512 px normales y con margen para máscaras, y un icono de 180 px para la pantalla de inicio de iPhone.
