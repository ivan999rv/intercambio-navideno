# Interruptor de emergencia de facturación de Tocó

El receptor `/budget` es una función HTTP en un servicio privado de Cloud Run. Una suscripción del proyecto de control recibe los avisos del tema existente `projects/toco-aaae8/topics/toco-budget-alerts`. El presupuesto permanece en la cuenta de Tocó. La función y su estado viven fuera de `toco-aaae8`, para que puedan confirmar un corte y conservar su registro. Si el tema de Tocó deja de funcionar tras el corte, las nuevas entregas pueden interrumpirse. [Notificaciones de presupuestos](https://docs.cloud.google.com/billing/docs/how-to/budgets-programmatic-notifications) · [Pub/Sub entre proyectos](https://docs.cloud.google.com/pubsub/docs/access-control)

| Ajuste | Valor |
| --- | --- |
| Presupuesto mensual fijo | $50 MXN |
| Alertas de gasto real | 10 %, 20 %, 40 %, 60 % y 100 % |
| Corte | `costAmount` ≥ $30 MXN |
| Modo inicial | `observe` |
| Instancias de Cloud Run | Mínimo 0, máximo 1, concurrencia 1 |
| Estado | Un objeto mensual en un bucket privado del proyecto de control |

## 1. Verificar el presupuesto existente con solo lectura

Ejecuta este bloque en PowerShell, desde la raíz del repositorio y con un operador que tenga acceso de lectura a Cloud Billing y Pub/Sub. Revisa el presupuesto por ID, no por el nombre visible. Los JSON se guardan en una carpeta temporal fuera del repositorio.

```powershell
$toco = 'toco-aaae8'
$scopeFolder = Join-Path ([IO.Path]::GetTempPath()) ('toco-billing-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scopeFolder | Out-Null
function Save-CloudJson($file, $command) {
  $json = & $command
  if ($LASTEXITCODE -ne 0 -or -not $json) { throw "No se pudo obtener $file" }
  $json -join "`n" | Set-Content -Encoding utf8 -LiteralPath (Join-Path $scopeFolder $file)
}
Save-CloudJson 'project.json' { gcloud projects describe $toco --format=json }
Save-CloudJson 'billing.json' { gcloud billing projects describe $toco --format=json }
$billing = Get-Content -Raw -LiteralPath (Join-Path $scopeFolder 'billing.json') | ConvertFrom-Json
$account = $billing.billingAccountName -replace '^billingAccounts/', ''
if (-not $billing.billingEnabled -or -not $account) { throw 'El enlace de facturación debe estar activo para esta comprobación' }
gcloud billing budgets list --billing-account=$account '--format=table(displayName,name)'
$budgetId = Read-Host 'ID del presupuesto existente, último segmento de su nombre'
Save-CloudJson 'budget.json' { gcloud billing budgets describe $budgetId --billing-account=$account --format=json }
$scope = node .\billing-control\check-scope.cjs (Join-Path $scopeFolder 'project.json') (Join-Path $scopeFolder 'billing.json') (Join-Path $scopeFolder 'budget.json') $account $budgetId
if ($LASTEXITCODE -ne 0) { throw 'Mantén el interruptor en simulación y revisa el alcance' }
$scope = $scope | ConvertFrom-Json
$scope
gcloud pubsub topics describe toco-budget-alerts --project=$toco
gcloud pubsub topics get-iam-policy toco-budget-alerts --project=$toco
```

El verificador exige el vínculo de facturación activo, el proyecto `toco-aaae8` como único proyecto del presupuesto, todos los servicios, el mes natural, el importe de $50 MXN, las cinco alertas de gasto real y exactamente el tema existente. Muestra el `etag` y el tratamiento de créditos. Revisa este último en Cloud Billing para confirmar si quieres que el importe de corte se calcule después de créditos. La cuenta `billing-budget-alerts@system.gserviceaccount.com` debe poder publicar. Revisa también los permisos heredados del tema y reserva la publicación a Cloud Billing y operadores de confianza. La firma OIDC de Pub/Sub autentica la entrega y los permisos del tema determinan quién puede introducir mensajes. [Formato y publicación](https://docs.cloud.google.com/billing/docs/how-to/budgets-programmatic-notifications) · [Filtros del presupuesto](https://docs.cloud.google.com/billing/docs/reference/budget/rest/v1/billingAccounts.budgets)

Si falla la lista de presupuestos, localiza el ID en **Cloud Billing → Budgets & alerts → presupuesto de Tocó** y ejecuta directamente `gcloud billing budgets describe` con ese ID. Mientras la API de lectura siga fallando, mantén el modo `observe` y deja pendiente el armado. La comprobación visual del alcance complementa la verificación del `etag` que exige el interruptor.

## 2. Preparar el despliegue en simulación tras aprobación

Usa un proyecto de control autorizado con facturación propia y preferiblemente con una cuenta de facturación separada. Los siguientes comandos crean recursos y cambian IAM. Mantén la simulación sin permiso de desvinculación. El operador necesita administrar los recursos indicados, crear la suscripción en el proyecto de control, adjuntarla al tema de Tocó y usar `iam.serviceAccounts.actAs` sobre las cuentas que asigna.

```powershell
$control = Read-Host 'Identificador del proyecto de control autorizado'
if (-not $control -or $control -eq $toco) { throw 'Selecciona un proyecto de control independiente' }
$region = 'us-central1'
$service = 'toco-billing-control'
$sub = 'toco-budget'
$deadTopic = 'toco-budget-dead'
$audience = 'https://toco-billing-control.invalid/pubsub'
$runtime = "toco-billing-runtime@$control.iam.gserviceaccount.com"
$push = "toco-billing-push@$control.iam.gserviceaccount.com"
$stateBucket = Read-Host 'Nombre globalmente único del futuro bucket de estado'
$controlNumber = gcloud projects describe $control '--format=value(projectNumber)'
$pubsubAgent = "service-$controlNumber@gcp-sa-pubsub.iam.gserviceaccount.com"

gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com pubsub.googleapis.com storage.googleapis.com iam.googleapis.com cloudresourcemanager.googleapis.com cloudbilling.googleapis.com billingbudgets.googleapis.com --project=$control
gcloud beta services identity create --service=pubsub.googleapis.com --project=$control
gcloud iam service-accounts create toco-billing-runtime --project=$control
gcloud iam service-accounts create toco-billing-push --project=$control
gcloud iam service-accounts add-iam-policy-binding $push --project=$control --member="serviceAccount:$pubsubAgent" --role=roles/iam.serviceAccountOpenIdTokenCreator

gcloud iam roles create TocoBudgetRead --project=$toco --title='Toco budget verification' --permissions=resourcemanager.projects.get,billing.resourcebudgets.read --stage=GA
gcloud projects add-iam-policy-binding $toco --member="serviceAccount:$runtime" --role="projects/$toco/roles/TocoBudgetRead"
```

El rol de lectura aprovecha el permiso para presupuestos de un solo proyecto. La cuenta de ejecución carece de permisos a nivel de cuenta de facturación. `toco-billing-push` solo invoca la función y el agente administrado de Pub/Sub puede emitir el token OIDC de esa cuenta. Si el presupuesto es global o las políticas de la organización impiden estos permisos, conserva la simulación y resuelve el alcance antes de continuar. Los roles amplios de facturación darían permisos ajenos al interruptor. [Permisos de la API de presupuestos](https://docs.cloud.google.com/billing/docs/access-control) · [Identidad de las suscripciones push](https://docs.cloud.google.com/pubsub/docs/authenticate-push-subscriptions)

Completa la configuración y crea el servicio con IAM habilitado. Una operación de Cloud Build también puede necesitar que el administrador de tu proyecto autorice a su identidad de compilación. Concede ese permiso a la identidad de compilación en el proyecto de control.

```powershell
$envFile = '.\billing-control\env.local.yaml'
@"
TOCO_CONTROL_MODE: "observe"
TOCO_CONTROL_PROJECT: "$control"
TOCO_CONTROL_BUCKET: "$stateBucket"
TOCO_BUDGET_SUBSCRIPTION: "projects/$control/subscriptions/$sub"
TOCO_PROJECT_NUMBER: "$($scope.projectNumber)"
TOCO_BILLING_ACCOUNT: "$account"
TOCO_BUDGET_ID: "$budgetId"
"@ | Set-Content -Encoding ascii -LiteralPath $envFile

gcloud run deploy $service --source .\billing-control --project=$control --region=$region --service-account=$runtime --ingress=internal --invoker-iam-check --no-allow-unauthenticated --min=0 --max=1 --concurrency=1 --cpu=1 --memory=256Mi --cpu-throttling --no-cpu-boost --timeout=60s --env-vars-file=$envFile
gcloud run services update $service --project=$control --region=$region --add-custom-audiences=$audience
gcloud run services add-iam-policy-binding $service --project=$control --region=$region --member="serviceAccount:$push" --role=roles/run.invoker
$runUrl = gcloud run services describe $service --project=$control --region=$region '--format=value(status.url)'

gcloud pubsub topics create $deadTopic --project=$control
gcloud pubsub subscriptions create toco-budget-dead-review --topic=$deadTopic --project=$control --message-retention-duration=7d --expiration-period=never
gcloud pubsub topics add-iam-policy-binding $deadTopic --project=$control --member="serviceAccount:$pubsubAgent" --role=roles/pubsub.publisher
gcloud pubsub subscriptions create $sub --project=$control --topic=toco-budget-alerts --topic-project=$toco --push-endpoint="$runUrl/budget" --push-auth-service-account=$push --push-auth-token-audience=$audience --ack-deadline=60 --message-retention-duration=1d --expiration-period=never --dead-letter-topic=$deadTopic --max-delivery-attempts=5 --min-retry-delay=30s --max-retry-delay=300s
gcloud pubsub subscriptions add-iam-policy-binding $sub --project=$control --member="serviceAccount:$pubsubAgent" --role=roles/pubsub.subscriber
gcloud pubsub subscriptions describe $sub --project=$control
gcloud run services get-iam-policy $service --project=$control --region=$region
gcloud run services logs read $service --project=$control --region=$region --limit=50
```

Confirma en la descripción de la suscripción el tema exacto, la identidad push, el envoltorio estándar y la audiencia. Confirma que `allUsers` y `allAuthenticatedUsers` carecen de acceso. Observa al menos una entrega genuina de Pub/Sub con HTTP 204. Por debajo de $30 MXN solo queda el registro HTTP. Al llegar al umbral en simulación se emite `would-unlink`. Haz las pruebas de mensajes fabricados en local o en una copia aislada. Agrega alertas operativas para `budget scope mismatch`, `verification or unlink failed`, respuestas 401/403 persistentes y mensajes pendientes en `toco-budget-dead-review`. Confirma que una persona reciba esas alertas fuera de Tocó. Los cinco intentos son aproximados. [Audiencia de Cloud Run](https://docs.cloud.google.com/run/docs/configuring/custom-audiences) · [Ajustes de escalado](https://docs.cloud.google.com/run/docs/configuring/max-instances) · [Mensajes fallidos](https://docs.cloud.google.com/pubsub/docs/dead-letter-topics)

## 3. Respaldar y armar

Antes de habilitar el corte, confirma el alcance nuevamente con el bloque de solo lectura y el `etag` vigente. Guarda y verifica un respaldo de Firestore y Auth que siga disponible tras desvincular Tocó. Usa un bucket privado de **otro proyecto** compatible con la ubicación de Firestore. El agente de Firestore necesita acceso a ese bucket para exportar. Separa el bucket de respaldo del bucket de estado. Guarda las cuentas exportadas en almacenamiento cifrado fuera del repositorio, con acceso limitado a los operadores de recuperación.

```powershell
gcloud firestore databases describe --database='(default)' --project=$toco
$backupBucket = Read-Host 'Bucket externo de respaldo autorizado, sin gs://'
$backupStamp = [DateTimeOffset]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$backupDestination = "gs://$backupBucket/toco/firestore/$backupStamp"
gcloud firestore export $backupDestination --database='(default)' --project=$toco
$encryptedFolder = Read-Host 'Ruta de una carpeta cifrada y protegida fuera del repositorio'
$authBackup = Join-Path $encryptedFolder "toco-auth-$backupStamp.json"
firebase auth:export $authBackup --format=json --project $toco
```

Confirma que la exportación terminó y conserva su ruta, el inventario de servicios, reglas, índices y configuración de autenticación. Prueba la restauración solo en un destino aislado autorizado. El respaldo de Auth puede contener hashes de contraseñas. Si necesitas restaurar usuarios con contraseña, revisa la compatibilidad de sus parámetros de hash y custodíalos por separado. La exportación de Firestore consume lecturas y puede generar cargos de almacenamiento. [Exportar y restaurar Firestore](https://firebase.google.com/docs/firestore/manage-data/export-import) · [Exportar y restaurar usuarios](https://firebase.google.com/docs/cli/auth)

Después del respaldo y con aprobación expresa para el corte, crea el estado privado y concede a la identidad de ejecución únicamente la desvinculación del proyecto Tocó. En Cloud Billing revisa que el enlace de su proyecto no esté bloqueado. Mantén los permisos de asociación únicamente para operadores humanos.

```powershell
gcloud storage buckets create "gs://$stateBucket" --project=$control --location=$region --uniform-bucket-level-access --public-access-prevention
gcloud iam roles create TocoCutState --project=$control --title='Toco cutoff state' --permissions=storage.objects.get,storage.objects.create,storage.objects.delete --stage=GA
gcloud storage buckets add-iam-policy-binding "gs://$stateBucket" --member="serviceAccount:$runtime" --role="projects/$control/roles/TocoCutState"
gcloud iam roles create TocoUnlinkOnly --project=$toco --title='Unlink billing for Toco only' --permissions=resourcemanager.projects.deleteBillingAssignment --stage=GA
gcloud projects add-iam-policy-binding $toco --member="serviceAccount:$runtime" --role="projects/$toco/roles/TocoUnlinkOnly"

$armedAfter = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
$settings = "TOCO_CONTROL_MODE=armed,TOCO_SCOPE_ETAG=$($scope.scopeEtag),TOCO_ARMED_AFTER=$armedAfter"
gcloud run services update $service --project=$control --region=$region --update-env-vars=$settings
gcloud run services update-traffic $service --project=$control --region=$region --to-latest
```

La función vuelve a leer el presupuesto en cada aviso que alcanza $30 MXN y exige el `etag` aprobado. Los cambios de presupuesto requieren volver a revisar y aprobar su versión. Solo procesa entregas del mes vigente del Pacífico, publicadas desde el armado y con una antigüedad máxima de 24 horas. El corte se decide con `costAmount`. Los mensajes que solo indican un umbral de previsión se descartan. En armado, una escritura condicional de Cloud Storage reserva la ejecución y otra sella el resultado mensual. Si se pierde la respuesta de Cloud Billing, un reintento consulta el estado antes de emitir otra desvinculación. El permiso `storage.objects.delete` permite reemplazar el objeto mediante su generación en el bucket de estado. [Desvinculación e IAM](https://docs.cloud.google.com/billing/docs/how-to/modify-project) · [Precondiciones de Cloud Storage](https://docs.cloud.google.com/storage/docs/request-preconditions)

## 4. Recuperar el servicio manualmente

1. Vuelve al modo `observe`, confirma que la revisión nueva recibe todo el tráfico y retira el permiso de desvinculación. Espera a que terminen las solicitudes ya iniciadas y comprueba los registros y mensajes pendientes. Conserva el marcador mensual para auditoría.

   ```powershell
   gcloud run services update $service --project=$control --region=$region --update-env-vars=TOCO_CONTROL_MODE=observe
   gcloud run services update-traffic $service --project=$control --region=$region --to-latest
   gcloud projects remove-iam-policy-binding $toco --member="serviceAccount:$runtime" --role="projects/$toco/roles/TocoUnlinkOnly"
   gcloud billing projects describe $toco
   ```

2. Revisa el gasto y su causa. Un operador humano con permiso de asociar la cuenta y actualizar el vínculo vuelve a habilitar la facturación cuando decida recuperar el servicio.

   ```powershell
   gcloud billing projects link $toco --billing-account=$account
   gcloud billing projects describe $toco
   ```

3. Verifica Auth, Firestore, Functions y Hosting. Recupera los servicios que lo requieran. Si falta información, evalúa restaurar desde la copia externa con el procedimiento de cada servicio. Una restauración directa de Firestore puede sobrescribir documentos con el mismo ID. En el mes del corte el marcador impide repetir automáticamente la operación para el mismo presupuesto. Mantén la supervisión manual hasta el mes siguiente o hasta una revisión operativa específica. [Recuperación de facturación](https://docs.cloud.google.com/billing/docs/how-to/modify-project)

## Costos, riesgos y pruebas locales

- Con 300 entregas al mes, dos segundos de ejecución por entrega, 1 vCPU y 256 MiB en Iowa, el procesamiento de Cloud Run costaría aproximadamente **US$0.015 al mes** a tarifa de lista antes del nivel gratuito. Con cuota gratuita disponible, ese procesamiento puede quedar en cero. El cálculo excluye Cloud Build, Artifact Registry, Pub/Sub, logs, respaldo, almacenamiento y reintentos. Revisa esos consumos en el proyecto de control. [Cloud Run](https://cloud.google.com/run/pricing) · [Pub/Sub](https://cloud.google.com/pubsub/pricing) · [Cloud Storage](https://cloud.google.com/storage/pricing) · [Artifact Registry](https://cloud.google.com/artifact-registry/pricing)
- Cloud Billing avisa después de registrar el consumo. La entrega puede tardar, repetirse o interrumpirse. El corte de $30 MXN es una reacción al gasto observado y los cargos posteriores pueden excederlo. Algunos recursos pueden requerir recuperación manual o perderse. Coordina cambios en el vínculo de facturación con el interruptor en simulación, ya que la API de desvinculación carece de una precondición atómica sobre la cuenta. [Limitaciones del corte por presupuesto](https://docs.cloud.google.com/billing/docs/how-to/disable-billing-with-notifications)
- Desde la raíz ejecuta `npm ci --prefix billing-control` y `npm test --prefix billing-control` con Node 22. Los servicios de Google y las claves de prueba se sustituyen en local. Las pruebas cubren los importes requeridos, rechazo de previsiones, antigüedad, alcance, autenticación, concurrencia y recuperación tras una respuesta perdida.
