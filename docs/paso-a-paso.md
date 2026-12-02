# Cómo se arma este proyecto, de 0 a 100

Guía para reconstruir el repo desde una carpeta vacía y entender por qué cada archivo existe y en qué orden conviene crearlo. Los comandos y las salidas esperadas son los reales: salen del `Makefile`, de los scripts y de los logs del CI (la [página](https://reyalejandro.github.io/terraform-aws-iac/) publica la salida completa de la última corrida de `make todo`).

Sobre el orden: el primer commit trajo los tres módulos, los dos entornos, los scripts y el CI juntos; los commits siguientes son arreglos (están en `git log` y en «Errores que aparecieron en el camino», al final). El orden de abajo es el lógico para rearmarlo: cada paso se apoya en el anterior y se puede probar antes de seguir.

## 0. Requisitos

| Qué instalar | Para qué |
|---|---|
| Git y una cuenta de GitHub | Versionar y, al final, correr el CI y publicar la página |
| Terraform 1.10 o superior (el CI usa 1.17.2) | Todo el proyecto. La 1.10 es el mínimo porque el bloqueo nativo del estado en S3 (`use_lockfile`) llegó en esa versión |
| Docker Engine con Compose | Levantar Moto, el emulador de AWS de código abierto. No hace falta cuenta de AWS ni se gasta plata |
| AWS CLI 2.13 o superior | Preparar el bucket del estado y la prueba de humo. Las versiones anteriores ignoran `AWS_ENDPOINT_URL` y los comandos irían a AWS real (el script lo comprueba y corta) |
| curl | Esperar a que Moto responda antes de usarlo |
| Make y Bash | `make` es el único punto de entrada; los scripts son Bash |
| TFLint 0.66.0 (opcional en local) | Lint con las reglas de AWS; el CI lo instala solo |
| Checkov (opcional en local) | Escaneo de seguridad; el CI lo corre con su acción |

## 1. Esqueleto del repo

Archivos: `.gitignore`, `.gitattributes`.

- `.gitignore` deja afuera el estado (`*.tfstate`), `.terraform/`, `plan.bin`, `plan.txt` y `.ami.env`. El estado nunca va al repo: vive en el bucket remoto.
- `.gitattributes` fuerza fin de línea LF en `.sh`, `.tf`, `.hcl`, `.yml` y el `Makefile`. Sin eso, un clon en Windows puede dejar los scripts con CRLF y Bash falla al correrlos.

## 2. Módulo de almacenamiento (el bucket)

Archivos: `modules/almacenamiento/versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`.

Se empieza por acá porque es el módulo más chico, no depende de los otros y es el que tiene pruebas de unidad.

- `versions.tf`: Terraform `>= 1.7` y proveedor `hashicorp/aws ~> 6.0`.
- `variables.tf`: `nombre_bucket` con una `validation` (3 a 63 caracteres, minúsculas, números, puntos y guiones), `dias_versiones_viejas`, `forzar_borrado` y `tags`.
- `main.tf`: el bucket y, en recursos separados (la forma vigente desde el proveedor 4), bloqueo de acceso público, versionado, cifrado AES256, ciclo de vida que borra versiones viejas y una política que niega todo lo que no venga por HTTPS.

```bash
terraform fmt -recursive
```

## 3. Prueba de unidad del módulo

Archivo: `modules/almacenamiento/tests/almacenamiento.tftest.hcl`.

Usa `mock_provider "aws" {}`: no crea nada ni pide credenciales. Tiene dos `run`: uno comprueba que el bucket es privado, versionado, cifrado y sin `force_destroy` por defecto; el otro pasa un nombre con mayúsculas y espera que la validación lo rechace (`expect_failures`).

```bash
terraform -chdir=modules/almacenamiento init -backend=false
terraform -chdir=modules/almacenamiento test
```

Salida esperada:

```
  run "bucket_privado_versionado_y_cifrado"... pass
  run "nombre_invalido_se_rechaza"... pass
Success! 2 passed, 0 failed.
```

## 4. Módulo de red

Archivos: `modules/red/versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`.

VPC con DNS, una subred pública y una privada por zona (`cidrsubnet`), Internet Gateway y tabla de ruteo pública, tabla de ruteo privada sin salida a internet (sin NAT, que cuesta por hora), un endpoint de tipo gateway de S3 en esa tabla (gratis: así el servidor privado llega a su bucket) y el grupo de seguridad por defecto sin reglas, para que nada lo use por accidente.

## 5. Módulo de cómputo

Archivos: `modules/computo/versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`.

Va después de red y almacenamiento porque recibe sus salidas: `vpc_id`, la subred privada y el `bucket_arn`.

- Grupo de seguridad: entra el puerto de la app sólo desde el CIDR de la VPC; sale sólo HTTPS.
- Rol de IAM que sólo puede listar su bucket y leer y escribir sus objetos, con su perfil de instancia.
- Instancia EC2 en la subred privada: sin IP pública, IMDSv2 obligatorio (`http_tokens = "required"`), disco raíz cifrado y `monitoring = var.monitoreo_detallado` (activado por defecto; ver el error 3).

## 6. Entornos `dev` y `prod`

Archivos, iguales en `envs/dev/` y `envs/prod/`: `providers.tf`, `variables.tf`, `main.tf`, `outputs.tf`, `terraform.tfvars`.

- `providers.tf`: Terraform `>= 1.10`, `backend "s3" {}` vacío (configuración parcial: el bucket y la clave llegan con `-backend-config`, así el mismo código sirve para el emulador y para una cuenta real), y el proveedor con `default_tags` (`Proyecto`, `Entorno`, `GestionadoPor = "terraform"`) y los `skip_*` y `s3_use_path_style` activados sólo si `var.emulador` es `true`.
- `main.tf`: conecta los tres módulos. El nombre del bucket es `<proyecto>-<entorno>-archivos-<sufijo>` y `monitoreo_detallado = !var.emulador`.
- `outputs.tf`: `vpc_id`, `bucket` e `instancia_id`. Los usa la prueba de humo.
- `terraform.tfvars`: lo único que cambia entre entornos. `dev`: `10.10.0.0/16`, dos zonas, `t3.micro`, versiones viejas 7 días, `forzar_borrado = true` (es descartable). `prod`: `10.20.0.0/16`, tres zonas, `t3.small`, 90 días, `forzar_borrado = false`.

Por qué un directorio por entorno y no workspaces: ver [decisiones](decisiones.md), punto 3.

## 7. Archivo de bloqueo del proveedor

Archivos: `.terraform.lock.hcl` en `envs/dev`, `envs/prod` y `modules/almacenamiento`.

Fija el proveedor AWS en 6.74.0 con sus checksums para Linux, macOS y Windows, así todos (local y CI) usan el mismo binario. Se genera en cada una de esas tres carpetas con `terraform providers lock` y una `-platform=` por sistema (por ejemplo `linux_amd64`, `darwin_arm64`, `windows_amd64`), y se commitea. Desde ahí, todos los `init` del `Makefile` llevan `-lockfile=readonly`: si una descarga no coincide con el checksum, falla.

## 8. El emulador y el estado remoto

Archivos: `docker-compose.yml`, `emulador.s3.tfbackend`, `scripts/preparar-emulador.sh`.

- `docker-compose.yml`: Moto 5.2.6 fijado por digest, publicado sólo en `127.0.0.1:${MOTO_PUERTO:-5001}`. No el 5000, que en macOS ocupa AirPlay.
- `emulador.s3.tfbackend`: bucket `tfstate-portfolio`, región, `use_path_style`, `use_lockfile = true` (bloqueo nativo en el mismo bucket, sin DynamoDB) y los `skip_*`. El endpoint no está acá: llega por `AWS_ENDPOINT_URL`.
- `scripts/preparar-emulador.sh`: comprueba la versión de la AWS CLI, espera con curl a que Moto responda en `/moto-api/`, crea el bucket del estado con versionado y elige una AMI del emulador. Por stdout imprime **sólo** `export TF_VAR_ami_id=...`; los mensajes van a stderr (ver el error 4).

## 9. El Makefile

Archivo: `Makefile`.

Exporta en un solo lugar todo lo del emulador: `MOTO_PUERTO` (5001), `AWS_ENDPOINT_URL`, región, credenciales falsas (`emulador`) y `TF_VAR_emulador = true`. Cada objetivo depende del anterior, así que `make apply` ya corre emulador, init y plan.

| Comando | Qué hace | Qué se espera ver |
|---|---|---|
| `make emulador` | `docker compose up -d` y el script del paso 8, que escribe `.ami.env` | `Estado remoto listo (s3://tfstate-portfolio) · AMI del emulador: ami-...` |
| `make init` | `init -lockfile=readonly -reconfigure` con el backend parcial y la clave `dev/terraform.tfstate` | `Successfully configured the backend "s3"!` y `Terraform has been successfully initialized!` |
| `make plan` | Guarda el plan en `plan.bin` y una copia legible en `plan.txt` | `Plan: 28 to add, 0 to change, 0 to destroy.` |
| `make apply` | Aplica `plan.bin` y después un apply dirigido al bucket (ver el error 5) | `Apply complete! Resources: 28 added, 0 changed, 0 destroyed.` y luego `Plan: 0 to add, 1 to change, 0 to destroy.` / `Apply complete! Resources: 0 added, 1 changed, 0 destroyed.`, con los avisos normales de `-target` («Resource targeting is in effect») |

`ENTORNO=prod make plan` hace lo mismo con prod.

## 10. La prueba de humo

Archivo: `scripts/prueba-humo.sh`.

Lee los `outputs` del entorno y pregunta a la API (no al estado de Terraform): VPC y bucket con la etiqueta `GestionadoPor=terraform`, bucket versionado y con el acceso público bloqueado, instancia con IMDSv2 y sin IP pública, endpoint gateway de S3 en la VPC. Corta en el primer `FALLA:`.

```bash
make humo
```

Salida esperada: `Prueba de humo OK: VPC y bucket etiquetados, bucket privado y versionado, instancia sin IP pública y con IMDSv2, endpoint de S3 para las subredes privadas.` y la línea de `aws s3 ls` con `terraform.tfstate`, que prueba que el estado quedó en el bucket remoto.

## 11. Idempotencia, destroy y el ciclo entero

| Comando | Qué hace | Qué se espera ver |
|---|---|---|
| `make sin-cambios` | `plan -detailed-exitcode`: sale con 2 si queda algo por cambiar | `No changes. Your infrastructure matches the configuration.` |
| `make destroy` | Destruye todo y `docker compose down` | `Destroy complete! Resources: 28 destroyed.` |
| `make todo` | `apply humo sin-cambios` y después `destroy`; si algo falla, corre `destroy` igual y sale con error | Todo lo anterior, en ese orden |

`make todo` es el inicio rápido del README y es literalmente lo que corre el CI en `main`.

## 12. Lint y seguridad

Archivos: `.tflint.hcl`, `.checkov.yaml`, y los `#checkov:skip` junto al recurso.

- `.tflint.hcl`: reglas recomendadas de Terraform y el plugin de AWS 0.50.0 (tipos de instancia inexistentes, argumentos obsoletos, declaraciones sin usar).
- `.checkov.yaml`: cinco excepciones con su motivo (replicación entre regiones, KMS propio, logs de acceso, notificaciones del bucket y flow logs de la VPC). Las otras tres van en línea: CKV_AWS_19 y CKV_AWS_21 en el bucket (error 2) y CKV_AWS_126 en la instancia (error 3).

```bash
make lint   # fmt -check, init -backend=false + validate de los dos entornos, tflint --recursive
make test   # el terraform test del paso 3
checkov -d . --config-file .checkov.yaml   # si lo tenés instalado
```

Salidas esperadas: `Success! The configuration is valid.` por entorno, TFLint sin hallazgos, `Success! 2 passed, 0 failed.` y en Checkov `Failed checks: 0`.

## 13. El CI

Archivo: `.github/workflows/terraform.yml`. Se dispara en pull requests, en push a `main` y a mano. Permisos por defecto de sólo lectura; todas las acciones fijadas por SHA de commit; Terraform 1.17.2 sin wrapper.

| Job | Cuándo | Qué corre |
|---|---|---|
| `calidad` | Siempre | `make lint test` (instala TFLint v0.66.0) |
| `seguridad` | Siempre | Checkov con `.checkov.yaml`; corta ante cualquier hallazgo |
| `plan` | Sólo en PR, matriz dev y prod | `make plan` contra un Moto efímero y comenta `plan.txt` en el PR (no en PR desde un fork, donde el token es de sólo lectura). Ejemplo real: el [PR #1](https://github.com/reyalejandro/terraform-aws-iac/pull/1) |
| `ciclo-completo` | Push a `main` o a mano | Ocupa el puerto 5000 (como AirPlay en una Mac), corre `make todo` guardando la salida, comprueba que Moto quedó apagado y escribe `site/evidencia.txt` con el resultado y la salida completa |
| `pagina` | Después de `ciclo-completo` en `main`, también si falló | Publica `site/` en GitHub Pages |

Para probarlo: push a una rama, abrir el PR y ver los dos comentarios del plan; después merge a `main` y:

```bash
gh run watch <id> -R <usuario>/terraform-aws-iac --exit-status
```

## 14. La página

Archivo: `site/index.html` (en inglés).

Lee `evidencia.txt`, que escribe el CI en cada corrida de `main`, y lo muestra con `textContent` (nunca como HTML). Para que el job `pagina` pueda publicar, en el repo hay que elegir **Settings → Pages → Source: GitHub Actions**. Comprobación:

```bash
curl -s -o /dev/null -w '%{http_code}\n' https://<usuario>.github.io/terraform-aws-iac/   # 200
```

Al principio la página tenía su propio workflow (`pages.yml`); después se unió a `terraform.yml` para que publique la evidencia de la misma corrida.

## 15. Documentación

`README.md` (qué resuelve, inicio rápido, arquitectura, pipeline, herramientas, qué salió mal y qué mejoraría) y [`docs/decisiones.md`](decisiones.md) (Moto en vez de LocalStack, bloqueo nativo, directorios por entorno, excepciones de Checkov).

## Errores que aparecieron en el camino

Tomados de «Qué salió mal y cómo lo resolví» del README, con el paso donde pegan:

1. **LocalStack dejó de ser libre** (pide cuenta y token). Paso 8: se usa Moto, que es de código abierto.
2. **Checkov marcaba el bucket sin versionado ni cifrado**, aunque los tiene: los busca dentro de `aws_s3_bucket` y desde el proveedor 4 van en recursos separados. Paso 12: CKV_AWS_19 y CKV_AWS_21 salteados sólo en ese recurso, con el motivo; `terraform test` y la prueba de humo los comprueban.
3. **El apply quedaba reintentando la instancia EC2**: Moto 5.2.6 no implementa `MonitorInstances`. Pasos 5 y 6: `monitoreo_detallado` activado por defecto y apagado sólo con `emulador = true`; CKV_AWS_126 salteado en ese recurso con el motivo.
4. **El inicio rápido estaba roto y el CI no lo veía**: el script imprimía un mensaje en stdout, `make` lo guardaba en `.ami.env` junto con el `export` y cargarlo fallaba con un error de sintaxis; el CI no usaba el Makefile. Pasos 8 y 13: los mensajes van a stderr y el CI corre literalmente `make todo`.
5. **El plan de idempotencia mostraba cambios en el bucket**: el proveedor 6.x manda las etiquetas dentro de `CreateBucket` y Moto las ignora. Pasos 9 y 10: contra el emulador, un `apply -target` al bucket las repone y la prueba de humo comprueba la etiqueta. En AWS real ese paso no hace falta.
