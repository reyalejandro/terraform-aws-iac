# Decisiones de arquitectura

Registro breve de las decisiones que no son obvias mirando el código.

## 1. Moto en lugar de LocalStack (diciembre de 2026)

**Contexto.** Quería probar el ciclo completo (apply, comprobación y destroy) en cada cambio sin una cuenta de AWS ni costo.
**Decisión.** Moto, el emulador de AWS de código abierto, levantado con Docker Compose (`make emulador`), igual en local y en GitHub Actions.
**Por qué.** Desde marzo de 2026 la imagen de LocalStack exige una cuenta y un token incluso para lo que antes era la edición Community. Moto corre sin registro y cubre lo que usa este proyecto: VPC, EC2, IAM, S3 y STS.
**Costo.** Moto no reproduce todo el comportamiento de AWS (por ejemplo, no hace cumplir de verdad las políticas de IAM). Por eso la prueba de humo comprueba la configuración que se pidió, no la seguridad efectiva.

## 2. Estado remoto en S3 con bloqueo nativo

**Decisión.** Backend `s3` con `use_lockfile = true` y versionado en el bucket del estado.
**Por qué.** Desde Terraform 1.10 el bloqueo se puede hacer en el mismo bucket, sin una tabla de DynamoDB aparte. El versionado permite recuperar un estado anterior si algo lo corrompe.
**Configuración parcial.** `backend "s3" {}` queda vacío en el código y los datos llegan con `-backend-config`: el mismo código sirve para el emulador y para una cuenta real.

## 3. Un directorio por entorno, no workspaces

**Decisión.** `envs/dev` y `envs/prod`, cada uno con su estado.
**Por qué.** Con directorios, el `plan` de prod no puede usar por error las variables de dev, y cada entorno puede tener permisos distintos en el pipeline. Los workspaces comparten código y backend, y un `terraform workspace select` olvidado aplica en el entorno equivocado.

## 4. Excepciones de Checkov documentadas

**Decisión.** Checkov corta el pipeline con cualquier hallazgo, salvo ocho reglas salteadas con su motivo: cinco en `.checkov.yaml` y tres en línea, junto al recurso.
**Por qué.** Las cinco del archivo suman costo o complejidad que no corresponde a este alcance (replicación entre regiones, KMS propio, logs de acceso, flow logs y notificaciones). Las tres en línea son falsos positivos o una limitación del emulador: CKV_AWS_21 y CKV_AWS_19 buscan versionado y cifrado dentro de `aws_s3_bucket`, pero desde el proveedor 4 viven en recursos separados (y `terraform test` y la prueba de humo los comprueban); CKV_AWS_126 marca el monitoreo detallado, que está activado por defecto y sólo se apaga contra Moto. Saltearlas en silencio o poner `soft_fail` haría que el control no controle nada.
