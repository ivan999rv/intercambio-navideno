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
