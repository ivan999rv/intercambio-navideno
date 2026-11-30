# Tocó

**La sorpresa comienza aquí**

Aplicación Flutter para organizar intercambios de regalos familiares. Esta fase incluye el arranque de Firebase y la identidad de Android y web.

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

En Firebase Console, abre **Configuración del proyecto → General → Tus apps** en `toco-aaae8`. Selecciona la app Android `com.example.intercambio_navideno` y descarga `google-services.json` a `android/app/google-services.json`. Comprueba que el JSON corresponde a ese paquete, al proyecto `toco-aaae8` y al ID de app que declara `firebase.json`. El archivo es local y Git lo ignora. Para CI, aprovisiónalo antes del build.

Con Firebase CLI instalada y una sesión con acceso al proyecto, la descarga equivalente desde la raíz es:

```sh
firebase apps:sdkconfig ANDROID 1:588967488053:android:0505a4494eaa6b010fdf7c --project toco-aaae8 --out android/app/google-services.json
```

La fase usa el proyecto existente con Spark. La descarga solamente lee la configuración de la app. La compilación web produce archivos locales. Antes de incorporar autenticación o datos reales, revisa los proveedores y dominios autorizados de Authentication y las reglas activas de Firestore en Firebase Console.

### Migración Android pendiente de autorización

El candidato para el identificador definitivo es `com.toco.intercambios`.

1. Confirma la disponibilidad del ID y registra una nueva app Android con ese paquete en el mismo proyecto Firebase. Conserva el registro anterior mientras haya instalaciones que lo usen.
2. Registra las huellas SHA-1/SHA-256 de desarrollo y distribución cuando sean requeridas para los servicios habilitados. Conserva la clave de firma privada fuera de Git.
3. Cambia coordinadamente `applicationId`, `namespace` y el paquete y ruta de `MainActivity`. Descarga el JSON de la nueva app y actualiza la configuración generada de FlutterFire para Android y web, conservando el registro web existente.
4. Valida el proyecto y app ID que inicializa el nuevo APK. El nuevo paquete se instala como otra aplicación y requiere un plan de transición si ya se repartió el APK anterior.

## Arquitectura

- `lib/app/` contiene la composición, configuración, tema y punto de entrada de navegación.
- `lib/core/services/` contiene el arranque de Firebase. La interfaz recibe una función de inicialización para probar éxito, error y reintento sin servicios remotos.
- `lib/shared/widgets/` aloja componentes reutilizables de presentación.
- `lib/features/startup/` contiene la pantalla inicial. Una vez inicializada, muestra la identidad; el destino posterior se incorporará en la navegación cuando exista.

Los próximos módulos serán autenticación, usuarios, grupos familiares, intercambios, participantes, invitaciones, preferencias, restricciones, sorteos y administración. Cada módulo incorporará sus pantallas en `presentation/`, los modelos en `domain/models/` y los contratos de repositorio en `domain/repositories/` cuando los necesite. Las implementaciones en `data/` encapsularán los SDK. Los servicios compartidos permanecen en `core/services/`. Los archivos de modelos y repositorios se introducirán con su primer uso.

Un futuro `participantId` será independiente del UID de Firebase Auth. Una cuenta podrá administrar varios participantes, incluidos menores sin cuenta. El modelo deberá representar la relación de gestión explícitamente, con alcance por grupo y permisos verificables. Los intercambios, preferencias, restricciones y asignaciones referenciarán `participantId`; el UID identifica a quien ejerce el permiso. Esta fase no crea colecciones ni procesa datos de participantes.

La interfaz usa el paquete oficial de Material (`material_ui`). El registro de plugins web generado por Flutter necesita `flutter_web_plugins`.

## Identidad

Los PNG oficiales de `assets/images/` se conservan. Android incluye iconos de lanzador por densidad y un icono adaptativo con fondo blanco y el arte centrado dentro de su zona segura. Web incluye favicon de 16 y 32 px, iconos de 192 y 512 px normales y con margen para máscaras, y un icono de 180 px para la pantalla de inicio de iPhone.