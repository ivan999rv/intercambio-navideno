# Publicación de Tocó en Android y web

Proyecto `toco-aaae8`. Hosting canónico `https://toco-aaae8.web.app`. Firestore Standard, base `(default)`, región `northamerica-south1`. Cloud Functions Gen 2 con Node 22 en `us-central1`. Los comandos de cambios remotos de esta guía se reservan para una publicación autorizada.

## Qué falta en producción

La revisión de solo lectura del 7 de diciembre de 2026 encontró correo y Google activos, los dominios `localhost`, `toco-aaae8.web.app` y `toco-aaae8.firebaseapp.com` autorizados, y el proyecto aún en Firebase Authentication estándar. `beforeCreate` no está registrado y la creación de cuentas por clientes está permitida. Las reglas publicadas difieren del repositorio, y Cloud CLI devolvió cero índices compuestos. Hosting sirve el manifiesto y `__/auth/handler`. Su `assetlinks.json` actual no anuncia `com.toco.intercambios`. FCM está habilitado. Cloud Functions, Cloud Run, Cloud Build, Eventarc, Artifact Registry y Cloud Scheduler estaban deshabilitados. Ninguno de estos ajustes se cambió durante la preparación.

## 1. Cerrar altas de clientes y preparar el acceso

Tras autorizar los cambios, en **Firebase Console → Authentication → Settings** actualiza a Firebase Authentication con Identity Platform. Deja habilitados correo/contraseña y Google. Mantén deshabilitados los proveedores que no usa Tocó, incluido el acceso anónimo. Cierra de inmediato las altas de clientes y mantenlas cerradas durante la preparación.

Desde PowerShell con un operador autorizado para `firebaseauth.configs.update` y `serviceusage.services.use`, usa el campo de la API documentado. El comando conserva los demás ajustes de Auth.

```powershell
$project = 'toco-aaae8'
$region = 'us-central1'
$webHost = 'toco-aaae8.web.app'
$authConfig = "https://identitytoolkit.googleapis.com/admin/v2/projects/$project/config"

function Set-TocoClientSignup([bool]$disabled) {
    $accessToken = gcloud.cmd auth print-access-token
    if ($LASTEXITCODE -ne 0 -or -not $accessToken) { throw 'Sesión de Google Cloud no disponible' }
    $headers = @{Authorization = "Bearer $accessToken"; 'x-goog-user-project' = $project}
    $body = @{client = @{permissions = @{disabledUserSignup = $disabled}}} | ConvertTo-Json -Depth 4
    $uri = $authConfig + '?updateMask=client.permissions.disabledUserSignup'
    $updated = Invoke-RestMethod -Uri $uri -Method Patch -Headers $headers -ContentType 'application/json' -Body $body
    if ($updated.subtype -ne 'IDENTITY_PLATFORM' -or [bool]$updated.client.permissions.disabledUserSignup -ne $disabled) {
        throw 'Identity Platform no devolvió el ajuste esperado'
    }
}

Set-TocoClientSignup $true
```

En **Google Cloud → Google Auth Platform → Clients**, abre el cliente OAuth **web** del proveedor Google de Firebase y agrega `https://toco-aaae8.web.app/__/auth/handler` a los URI de redirección autorizados. Conserva el URI `firebaseapp.com` existente. Comprueba en **Audience** que las cuentas de la familia tengan acceso si el consentimiento está en modo Testing. El cliente web de Tocó usa su mismo dominio en Hosting y conserva la ventana emergente en el gesto del botón. El acceso por correo sigue disponible en Safari/PWA. [Configuración de Identity Platform](https://docs.cloud.google.com/identity-platform/docs/reference/rest/v2/Config) · [Firebase Auth en navegadores con almacenamiento restringido](https://firebase.google.com/docs/auth/web/redirect-best-practices)

## 2. Preparar las identidades y desplegar el backend

En la ventana autorizada, habilita las APIs necesarias. FCM ya está habilitado y `pubsub.googleapis.com` respalda el tema existente. Conserva el interruptor y presupuesto fuera de este procedimiento.

```powershell
gcloud.cmd services enable cloudfunctions.googleapis.com run.googleapis.com cloudbuild.googleapis.com eventarc.googleapis.com artifactregistry.googleapis.com cloudscheduler.googleapis.com --project=$project
gcloud.cmd iam service-accounts create toco-functions-runtime --project=$project --display-name='Toco Functions Runtime'
$runtime = "toco-functions-runtime@$project.iam.gserviceaccount.com"
gcloud.cmd iam roles create TocoAuthLookup --project=$project --title='Toco Auth Lookup' --permissions=firebaseauth.users.get --stage=GA
gcloud.cmd iam roles create TocoFcmSend --project=$project --title='Toco FCM Send' --permissions=cloudmessaging.messages.create --stage=GA
gcloud.cmd projects add-iam-policy-binding $project --member="serviceAccount:$runtime" --role=roles/datastore.user
gcloud.cmd projects add-iam-policy-binding $project --member="serviceAccount:$runtime" --role="projects/$project/roles/TocoAuthLookup"
gcloud.cmd projects add-iam-policy-binding $project --member="serviceAccount:$runtime" --role="projects/$project/roles/TocoFcmSend"
gcloud.cmd projects add-iam-policy-binding $project --member="serviceAccount:$runtime" --role=roles/eventarc.eventReceiver

$operator = gcloud.cmd config get-value account
gcloud.cmd iam service-accounts add-iam-policy-binding $runtime --project=$project --member="user:$operator" --role=roles/iam.serviceAccountUser
```

Si la cuenta o los roles ya existen, inspecciónalos y aplica únicamente las vinculaciones pendientes. El bloque supone un operador humano. Si tu despliegue usa una cuenta de servicio, cambia el tipo de principal a `serviceAccount`. Además de `actAs`, el operador necesita los permisos de despliegue de Functions, Hosting, reglas e índices. `gcloud.cmd builds get-default-service-account --project=$project` permite identificar la cuenta de compilación. Si el despliegue indica que le faltan permisos, aplica al principal de Cloud Build los permisos que faltan según la guía oficial de compilación de Functions. La cuenta de ejecución de Tocó usa ADC, lectura de Auth, lectura y escritura de Firestore y envío FCM. El CLI usa esa cuenta para Eventarc y para la tarea programada. Si un disparador activo responde 401/403, comprueba su identidad y concede `roles/run.invoker` únicamente en su servicio destino. La cuenta no requiere una clave JSON ni permisos de facturación. [IAM de Firebase](https://firebase.google.com/docs/projects/iam/permissions) · [Compilación de Functions](https://docs.cloud.google.com/functions/docs/building) · [IAM de Eventarc](https://docs.cloud.google.com/eventarc/standard/docs/functions/roles-permissions)

Desde la raíz del repositorio, prepara la sesión con Node 22. El script usa el Node 22 portátil de este entorno si está disponible. También acepta `-NodeExe 'C:\ruta\a\node22\node.exe'`. Los comandos `.cmd` ejecutan npm y Firebase con ese mismo binario, incluido el `npm` que llama Firebase en `predeploy`. Usa la misma sesión de PowerShell para desplegar. Las reglas y los índices se despliegan antes del backend. Espera a que los siete índices del repositorio estén `READY` antes de probar las consultas de la aplicación. Conserva cualquier índice externo que siga en uso si el CLI solicita una eliminación.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -NoExit -File .\tool\enter-node22.ps1
```

En la nueva sesión, desde la raíz del repositorio:

```powershell
$project = 'toco-aaae8'
$region = 'us-central1'
$webHost = 'toco-aaae8.web.app'
node.exe --version
npm.cmd --loglevel=verbose --version
firebase.cmd --version
npm.cmd ci --prefix functions
if ($LASTEXITCODE -ne 0) { throw 'Falló la instalación de dependencias de Functions' }
if (-not (Test-Path -LiteralPath .\functions\.env.toco-aaae8)) {
    Copy-Item -LiteralPath .\functions\production.env.example -Destination .\functions\.env.toco-aaae8
}
# Si vas a probar FCM real durante esta publicación, cambia TOCO_NOTIFICATIONS_ENABLED a true en ese archivo.
# Conserva TOCO_ENFORCE_APP_CHECK=false durante la primera verificación en dispositivos.
firebase.cmd deploy --only 'firestore:rules,firestore:indexes' --project $project
if ($LASTEXITCODE -ne 0) { throw 'Falló el despliegue de Firestore' }
gcloud.cmd firestore indexes composite list '--database=(default)' --project=$project '--format=table(name,state)'
firebase.cmd deploy --only functions --project $project
gcloud.cmd functions describe admitNewAccount --gen2 --region=$region --project=$project '--format=value(state)'
gcloud.cmd eventarc triggers list --location=northamerica-south1 --project=$project
gcloud.cmd scheduler jobs list --location=$region --project=$project
```

Confirma que `beforeCreate` apunta a `admitNewAccount` en **Authentication → Settings → Blocking functions**. Verifica que Eventarc reciba eventos en México y que las Functions de destino se ejecuten en Iowa. La base está en México y el CLI de Firebase toma su ubicación al crear los disparadores de Firestore, mientras los callables y Android/web apuntan a Iowa. El emulador no valida índices compuestos ni el enrutamiento entre regiones. [Ubicación de Eventarc](https://docs.cloud.google.com/eventarc/docs/locations) · [Límites del emulador](https://firebase.google.com/docs/emulator-suite/connect_firestore)

Una vez creadas las imágenes, y tras revisar la retención prevista en `us-central1`, la limpieza opcional es `firebase.cmd functions:artifacts:setpolicy --project toco-aaae8 --location us-central1 --days 7`.

## 3. Generar el APK definitivo y publicar la web

El firmante crea o reutiliza la clave definitiva. Si hay un APK release que deba actualizarse, reutiliza su mismo certificado. Guarda el almacén fuera del repositorio en una ruta con copia cifrada y conserva contraseñas por separado. `keytool` pedirá las contraseñas interactiva y localmente.

```powershell
# Ejecuta solo si todavía no existe la clave definitiva de Tocó.
$keystore = Read-Host 'Ruta absoluta privada para toco-release.jks'
keytool.exe -genkeypair -v -storetype JKS -keystore $keystore -alias toco-release -keyalg RSA -keysize 2048 -validity 10000
keytool.exe -list -v -keystore $keystore -alias toco-release
if (-not (Test-Path -LiteralPath .\android\key.properties)) {
    Copy-Item -LiteralPath .\android\key.properties.example -Destination .\android\key.properties
}
```

Completa `android/key.properties` en un editor local. En **Firebase Console → Project settings → General → Your apps → Tocó Android** registra las huellas SHA-1 y SHA-256 de esa clave en `com.toco.intercambios`. Descarga nuevamente `google-services.json` a `android/app/google-services.json`. Verifica que corresponde a `toco-aaae8`, al paquete definitivo y que incluye los clientes OAuth Android y web. La copia local anterior se preparó con un certificado previo. Nunca uses para distribución un certificado de prueba o debug. [Firma de Flutter Android](https://docs.flutter.dev/deployment/android) · [App Links de Android](https://developer.android.com/training/app-links/verify-applinks)

```powershell
flutter pub get
flutter build apk --release --no-pub --dart-define=TOCO_ENV=production --dart-define=TOCO_ENABLE_ANDROID_PUSH=true
$apk = '.\build\app\outputs\flutter-apk\app-release.apk'
$apksigner = Read-Host 'Ruta completa a apksigner.bat en build-tools del SDK Android'
$signatures = & $apksigner verify --print-certs $apk
if ($LASTEXITCODE -ne 0) { throw 'La firma del APK no se pudo verificar' }
$signatures
$cert = $signatures | Select-String '^Signer #1 certificate SHA-256 digest: ([A-Fa-f0-9]{64})$'
if (@($cert).Count -ne 1) { throw 'No se pudo identificar el SHA-256 del certificado del APK' }
$releaseSha256 = $cert.Matches[0].Groups[1].Value
flutter build web --release --no-pub --no-wasm-dry-run --dart-define=TOCO_ENV=production
if ($LASTEXITCODE -ne 0) { throw 'La compilación web falló' }
node .\tool\write_android_app_links.cjs $releaseSha256
if ($LASTEXITCODE -ne 0) { throw 'No se pudo preparar assetlinks.json' }
firebase.cmd deploy --only hosting --project $project
Invoke-RestMethod "https://$webHost/.well-known/assetlinks.json"
Get-FileHash -LiteralPath $apk -Algorithm SHA256
```

Comprueba que la huella de `apksigner` coincide con la que registraste antes de subir Hosting. `assetlinks.json` se genera en `build/web` desde la firma verificada del APK. El comando imprime también el SHA-256 del **archivo** APK para compartir su integridad, distinto de la huella del certificado. Distribuye el APK por WhatsApp y comparte `https://toco-aaae8.web.app` para iPhone y escritorio. Aumenta `versionCode` en cada actualización y conserva el identificador y el firmante. Revisa el calendario de verificación de desarrolladores de Android para distribución externa según el país. [Calendario de verificación de Android](https://developer.android.com/blog/posts/android-developer-verification-2027)

Hosting sirve la aplicación desde la raíz y tiene revalidación de caché para el punto de entrada. Para iPhone, abre la URL en Safari y usa **Compartir → Añadir a pantalla de inicio**. El manifiesto está en español y conserva los iconos oficiales, incluidos 180 px para iPhone y 192/512 px para la PWA. La app usa conexión para autenticación e intercambios. La campana web funciona con Firestore. FCM está preparado para Android y requiere un dispositivo con servicios compatibles de Google y autorización de notificaciones. [Mensajería Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/get-started) · [Web de Flutter](https://docs.flutter.dev/platform-integration/web/faq)

## 4. Aprovisionar al primer superadministrador y abrir solo por invitación

En **Authentication → Users** elige la cuenta real de su titular. Si falta, créala administrativamente mientras `disabledUserSignup=true`. El titular puede usar el restablecimiento de contraseña para establecer una credencial propia, iniciar sesión y completar la verificación del correo y su nombre. Usa el UID visible en Firebase Console después de confirmar la identidad. El operador ADC necesita lectura de la configuración y de usuarios de Identity Platform, `serviceusage.services.use` para la consulta de configuración y acceso de escritura limitado a Firestore durante el aprovisionamiento. Haz la operación mientras las altas de clientes permanezcan cerradas.

```powershell
gcloud.cmd auth application-default login
$env:GOOGLE_CLOUD_PROJECT = 'toco-aaae8'
$env:TOCO_PROVISION_CONFIRM = 'toco-aaae8'
$uidInicial = Read-Host 'UID real, activo y verificado del titular'
node .\functions\tools\bootstrap-production.cjs --check $uidInicial
if ($LASTEXITCODE -ne 0) { throw 'El UID no está listo o Identity Platform permite altas públicas' }
node .\functions\tools\bootstrap-production.cjs --initialize $uidInicial
if ($LASTEXITCODE -ne 0) { throw 'El aprovisionamiento inicial falló' }
Remove-Item Env:TOCO_PROVISION_CONFIRM
```

El comando realiza una transacción idempotente. Registra el primer rol, el historial y el censo con máximo 50 y altas suspendidas. Si ya hay otra inicialización o un perfil que no coincide con Auth, detén el aprovisionamiento y revisa el caso antes de tocar documentos. `--check` valida la configuración de Auth y el UID con consultas de solo lectura. Comprueba en la sesión del titular que aparezca Superadministración y confirma de nuevo `beforeCreate`. En el PowerShell donde definiste `Set-TocoClientSignup`, ejecuta `Set-TocoClientSignup $false` con el registro de Tocó aún suspendido. Comprueba que un intento sin invitación no crea usuario. Si falla el bloqueo, usa `Set-TocoClientSignup $true` antes de distribuir. Abre el registro por invitación desde **Superadministración → Límites** cuando pasen las comprobaciones.

Dos recorridos cubren la primera publicación. En un Android firmado verifica inicio de sesión con Google, apertura de un enlace compartido y un push real tras conceder permiso. Para generar el push, envía una invitación a la cuenta de Tocó desde otro usuario autorizado. En un iPhone comprueba el enlace de invitación, Google en Safari o en la app de pantalla de inicio y el acceso alternativo por correo. Usa una invitación desechable creada en producción durante la prueba autorizada y conserva el registro cerrado hasta verificar `beforeCreate`. Añade App Check más adelante, tras medir compatibilidad con Play Integrity fuera de Google Play y reCAPTCHA Enterprise en web.

## Consumo y protección

Las funciones tienen cero instancias mínimas. Callables generales y Auth admiten dos instancias y concurrencia 20. Los eventos admiten dos y concurrencia 8. Sorteo, eliminación y Scheduler admiten una con concurrencia 1. Las cuotas por usuario están entre 4 y 40 operaciones por minuto. La preparación de registro corta invitaciones inválidas antes de buscar el resto de documentos. La campana comparte listeners, Inicio consulta hasta tres próximos intercambios por grupo y el historial muestra ventanas de 12. Consultas vacías, índices y reglas pueden generar lecturas facturables.

El Scheduler actual ejecuta una tarea por hora, unas **720 ejecuciones en 30 días**. Consulta la cola de eventos en cada ejecución y la de push solo cuando FCM está habilitado en Functions. Los recordatorios agregan sus propias consultas. Cloud Scheduler tiene tres trabajos gratuitos por cuenta de facturación, según disponibilidad. Functions, operaciones de Firestore, TTL, imágenes, logs y transferencia entre regiones tienen consumo propio. La verificación de 33 usuarios en emulador comprueba el comportamiento de la aplicación. La latencia real y el plazo de siete segundos de la función de Auth se comprueban tras publicar. [Precios de Scheduler](https://cloud.google.com/scheduler/pricing) · [Eventos bloqueantes de Auth](https://firebase.google.com/docs/functions/auth-blocking-events)
