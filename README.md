# Tocó

**La sorpresa comienza aquí**

Aplicación Flutter para organizar intercambios de regalos familiares. Incluye la bienvenida, la autenticación y una pantalla principal provisional para Android y web.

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

Para ejecutar las pruebas de reglas, detén la instancia anterior de Emulator Suite si sigue ocupando los puertos y ejecuta:

```sh
firebase emulators:exec --only auth,firestore --project toco-aaae8 "node --test test/emulator/firestore_rules_test.mjs"
```

Las pruebas `flutter test` usan repositorios simulados. La prueba Node verifica las reglas locales con identidades sintéticas de Auth Emulator y operaciones reales del emulador de Firestore.

### Firebase en producción

La compilación normal usa Authentication de `toco-aaae8` y deja la escritura de perfiles deshabilitada. Para publicar el módulo de perfiles, revisa y despliega las reglas bajo autorización expresa y habilita su repositorio en la aplicación. El perfil usa `users/{uid}`, se crea después de verificar el correo y conserva `createdAt` al sincronizar cambios. El documento solo admite los campos del perfil. Los roles de grupo tendrán su propio modelo cuando se incorporen.

Los dominios autorizados comprobados son `localhost`, `toco-aaae8.firebaseapp.com` y `toco-aaae8.web.app`. Para un futuro dominio, agrégalo en **Firebase Console → Authentication → Settings → Authorized domains** sin protocolo ni puerto. En Safari, toca «Continuar con Google» directamente y permite la ventana emergente si queda bloqueada. También puedes iniciar sesión por correo y contraseña. Si se decide ofrecer redirección en el futuro, configura primero el dominio de autenticación y el URI OAuth `https://<dominio>/__/auth/handler` según la guía [de Firebase para navegadores con almacenamiento de terceros restringido](https://firebase.google.com/docs/auth/web/redirect-best-practices).

En Android, vuelve a descargar `google-services.json` para `com.toco.intercambios` después de añadir una huella de un nuevo certificado. El certificado de distribución requiere sus propias huellas SHA-1 y SHA-256 en **Configuración del proyecto → Tus apps → Tocó Android**.

## Arquitectura

- `lib/app/` contiene la composición, configuración, tema y punto de entrada de navegación.
- `lib/core/services/` contiene el arranque de Firebase. La aplicación recibe una función de inicialización y una fábrica del controlador de sesión para poder probar ambos flujos con repositorios simulados.
- `lib/shared/widgets/` aloja componentes reutilizables de presentación.
- `lib/features/startup/` contiene la pantalla inicial. Coordina la bienvenida y el arranque de Firebase antes de abrir el flujo de autenticación.

- `lib/features/auth/` contiene los formularios, el controlador de sesión, los servicios y los repositorios. `lib/features/home/` contiene la pantalla provisional de las cuentas verificadas.

Los próximos módulos serán grupos familiares, intercambios, participantes, invitaciones, preferencias, restricciones, sorteos y administración. Cada módulo incorporará sus pantallas en `presentation/`, los modelos en `domain/models/` y los contratos de repositorio en `domain/repositories/` cuando los necesite. Las implementaciones en `data/` encapsularán los SDK. Los servicios compartidos permanecen en `core/services/`. Los archivos de modelos y repositorios se introducirán con su primer uso.

Un futuro `participantId` será independiente del UID de Firebase Auth. Una cuenta podrá administrar varios participantes, incluidos menores sin cuenta. El modelo deberá representar la relación de gestión explícitamente, con alcance por grupo y permisos verificables. Los intercambios, preferencias, restricciones y asignaciones referenciarán `participantId`; el UID identifica a quien ejerce el permiso. La gestión de participantes se incorporará con sus módulos.

La interfaz usa el paquete oficial de Material (`material_ui`). El registro de plugins web generado por Flutter necesita `flutter_web_plugins`.

## Identidad

Los PNG oficiales de `assets/images/` se conservan. Android incluye iconos de lanzador por densidad y un icono adaptativo con fondo blanco y el arte centrado dentro de su zona segura. Web incluye favicon de 16 y 32 px, iconos de 192 y 512 px normales y con margen para máscaras, y un icono de 180 px para la pantalla de inicio de iPhone.