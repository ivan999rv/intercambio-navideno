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

El directorio permite listar las referencias sin edad ni nombre. Firestore autoriza la ficha del nombre mediante lecturas puntuales. Crear un vínculo y su ficha es una operación atómica. Cambiar el nombre guarda primero el perfil privado y actualiza las fichas de los grupos vinculados. Si una actualización se interrumpe, la ficha anterior queda oculta y el responsable puede publicar el nombre vigente en **Grupos vinculados → Sincronizar vínculos**. La desactivación del perfil o la salida del responsable del grupo revoca las lecturas posteriores de la ficha. Si el responsable regresa al grupo, debe vincular el perfil de nuevo. La interfaz consulta los cambios al entrar o pulsar **Actualizar personas vinculadas**.

### Prueba manual en Chrome

1. Deja Auth y Firestore Emulator activos y usa el Flutter Web local iniciado con `--dart-define=TOCO_USE_EMULATORS=true`. Si necesitas relanzar solo la aplicación, usa `flutter run -d chrome --web-hostname localhost --web-port 5000 --dart-define=TOCO_USE_EMULATORS=true`. Comprueba en la terminal del emulador que cargó las reglas actuales. Usa cuentas y grupos desechables para preservar los datos de prueba existentes.
2. Abre el menú ⋮ de Inicio. Comprueba que las tarjetas mantienen su posición y que el menú se cierra al pulsar fuera o con Escape. Entra en **Personas a mi cargo**, revisa el contador y vuelve con la flecha. Usa **Mi perfil** para comprobar que esa pantalla muestra los datos de la cuenta principal.
3. En **Personas a mi cargo → Agregar persona**, intenta guardar el nombre vacío y una edad como `-1` o `8.5`. Registra un nombre válido con la edad vacía. Abre el menú ⋮ de la tarjeta, elige **Editar perfil**, añade una edad adulta y comprueba que se ve en la tarjeta privada.
4. En el menú de esa tarjeta, elige **Grupos vinculados** y vincula el perfil a dos grupos. Confirma que el nombre aparece en **Personas vinculadas al grupo** y que la edad solo se ve desde la cuenta responsable. Si editas el nombre, pulsa **Actualizar personas vinculadas** en ambos grupos. Ante un problema de sincronización, usa **Sincronizar vínculos**.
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

En **Detalle del intercambio → Restricciones del sorteo**, un administrador puede restringir quién regala a quién. **Aplicar en ambos sentidos** guarda las dos direcciones en una operación atómica. Cada documento de `groups/{groupId}/exchanges/{exchangeId}/restrictions/{restrictionId}` contiene los dos identificadores y la fecha de creación. La clave deriva de ambos identificadores en orden y escapa el delimitador. Las reglas validan la inscripción, la membresía y el estado activo de los perfiles en el momento de escribir. Las restricciones existentes pueden eliminarse mientras el intercambio siga editable, incluso si una persona dejó de participar.

**Realizar sorteo** abre una confirmación en modo simulación. El emparejamiento bipartito por caminos aumentantes baraja participantes y opciones con `Random.secure()`. Encuentra una asignación completa cuando existe y acepta ciclos independientes. La simulación admite de 2 a 100 participantes para acotar el trabajo en móviles. Antes y después del cálculo vuelve a leer el estado, las inscripciones y las restricciones para detectar cambios observables. La interfaz solo muestra si existe una solución y descarta el mapa de asignaciones. Las lecturas de la simulación son independientes y no equivalen a una transacción.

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

- Cierra la selección y usa **Realizar sorteo**. La función valida la cuenta, el rol, las inscripciones vigentes y las restricciones. Genera una asignación de 2 a 100 participantes con aleatoriedad criptográfica y guarda cada documento privado en `assignments/{giverId}` junto con el estado `drawn` en una transacción. Las llamadas repetidas devuelven el estado confirmado. El cliente recibe únicamente el estado. [Transacciones de Firestore](https://firebase.google.com/docs/firestore/transaction-data-contention)
- **¿Quién te Tocó?** presenta el resultado de tu perfil o de una persona a tu cargo con autorización vigente. El regalo se abre al tocarlo y muestra el nombre asignado, el presupuesto, la entrega y las preferencias vigentes disponibles.
- **Revelación administrativa** muestra inicialmente solo las personas que regalan. Para ver un resultado individual o todos, confirma la advertencia y vuelve a autenticarte. En local, usa contraseña en Android o contraseña y Google simulado en la web. Android usa además biometría fuerte cuando está disponible en Android 11 o superior. El servidor verifica el rol activo y que la autenticación tenga como máximo cinco minutos. Esta vista entrega solo los nombres de quien regala y quien recibe.
- Las reglas bloquean en forma directa todas las lecturas, consultas y escrituras de asignaciones desde los SDK de cliente. Las funciones solo operan con Auth y Firestore en emuladores de la misma máquina. La aplicación conecta esas funciones al iniciarse con `TOCO_USE_EMULATORS=true`.

Las pruebas de integración usan el mismo aislamiento descrito arriba y reservan además el puerto `15001` para Functions. Ejecuta las dos suites en turnos porque comparten los puertos aislados.

```powershell
npm.cmd --prefix functions test
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\test\emulator\run_firestore_rules_tests.ps1 -Backend
```

Para publicar el sorteo, el Bloque 3.10 debe revisar la habilitación fuera del emulador, la cuenta de servicio y sus permisos, los proveedores de autenticación y las compilaciones de distribución. Desplegar Cloud Functions requiere autorización para el plan Blaze. [Planes de Firebase](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans) · [Cloud Functions y facturación](https://firebase.google.com/docs/functions/faq-and-troubleshooting)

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
