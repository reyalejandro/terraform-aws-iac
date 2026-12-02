# Infraestructura en AWS con Terraform, probada de punta a punta en cada cambio

[![Terraform](https://github.com/reyalejandro/terraform-aws-iac/actions/workflows/terraform.yml/badge.svg)](https://github.com/reyalejandro/terraform-aws-iac/actions/workflows/terraform.yml)

Una red de dos zonas, un servidor de aplicación privado y un bucket de archivos en AWS, en módulos reutilizables y con dos entornos. El pipeline no sólo valida el código: en cada push a `main` corre el mismo comando del inicio rápido (`make todo`), que crea la infraestructura contra un emulador de AWS, comprueba por API que quedó como promete el código, verifica que un segundo plan no tiene cambios y la destruye.

> **English summary.** Modular Terraform (network, compute, storage) with dev and prod environments, S3 remote state with native locking, `terraform test` unit tests with a mocked provider, TFLint and Checkov gates, an informational dev/prod plan posted as a comment on pull requests, a committed provider lock file, and on `main` the same `make todo` you run locally: apply → API smoke test → no-drift check → destroy against Moto, an open-source AWS emulator. No cloud account or cost needed. **Project page (English): https://reyalejandro.github.io/terraform-aws-iac/**

## Qué resuelve

Crear infraestructura a mano en la consola no se puede revisar, repetir ni deshacer con seguridad. Acá todo está en código, cada cambio pasa por controles de calidad y seguridad, el revisor ve en el pull request qué plan generaría el cambio y el pipeline demuestra que el código realmente crea, cumple lo prometido y destruye la infraestructura, sin cuenta de AWS ni costo.

## Inicio rápido

Con Docker (con Compose), Terraform 1.10 o superior, la AWS CLI 2.13 o superior (las anteriores ignoran `AWS_ENDPOINT_URL` e irían a AWS real; el script lo comprueba), curl y Make:

```bash
git clone https://github.com/reyalejandro/terraform-aws-iac && cd terraform-aws-iac && make todo
```

`make todo` levanta Moto en `127.0.0.1:5001` (no el 5000, que en macOS ocupa AirPlay; otro puerto: `make todo MOTO_PUERTO=5002`), inicializa el estado remoto, aplica `dev`, corre la prueba de humo, comprueba que un segundo plan no tiene cambios y destruye todo (el destroy corre aunque falle un paso). Es exactamente lo que corre el CI en cada push a `main`, así que si el badge está en verde, este comando funciona. Sin Docker se puede correr igual lo que no crea nada: `terraform fmt -check -recursive` y `make test` (pruebas con proveedor simulado).

## Arquitectura

```mermaid
flowchart TB
  subgraph VPC["VPC 10.10.0.0/16 · dos zonas"]
    subgraph Pub["Subredes públicas"]
      IGW["Internet Gateway"]
    end
    subgraph Priv["Subredes privadas"]
      EC2["EC2 app<br/>sin IP pública · IMDSv2<br/>disco cifrado"]
      EP["Endpoint gateway de S3<br/>(sin NAT: no sale a internet)"]
    end
    SG["Grupo de seguridad<br/>entra: puerto app desde la VPC<br/>sale: HTTPS"]
  end
  S3[("S3 archivos<br/>privado · versionado · cifrado<br/>sólo HTTPS")]
  ROL["Rol IAM<br/>sólo su bucket"]
  EC2 --- SG
  EC2 -- "perfil de instancia" --> ROL
  ROL -- "Get/Put/List" --> S3
  EC2 -. "red" .-> EP -.-> S3
  ESTADO[("S3 estado de Terraform<br/>versionado · bloqueo nativo")]
```

## El pipeline

```mermaid
flowchart LR
  PR["Pull request"] --> Q["calidad<br/>fmt · validate · terraform test · TFLint"]
  PR --> SEC["seguridad<br/>Checkov"]
  Q --> PL["plan dev y prod contra un Moto efímero<br/>comentado en el PR (informativo)"]
  SEC --> PL
  M["Push a main"] --> Q2["calidad + seguridad"]
  Q2 --> C["make todo contra Moto<br/>apply → humo → sin cambios → destroy"]
  C --> PG["página de GitHub Pages<br/>con la salida de esa corrida"]
```

| Paso | Qué asegura |
|---|---|
| `make lint`: `terraform fmt -check`, `validate` y TFLint | Código legible y válido en los dos entornos (el CI corre `make lint test`, los mismos comandos que en local) |
| `terraform test` con `mock_provider` | Reglas del módulo de almacenamiento (privado, versionado, cifrado, nombre válido) sin crear nada |
| TFLint con el plugin de AWS | Errores que `validate` no ve (tipos de instancia inexistentes, argumentos obsoletos) |
| Checkov | Malas prácticas de seguridad; corta el pipeline, con excepciones documentadas |
| Plan en el PR | El revisor ve qué cambiaría en dev y en prod (ejemplo real: los dos comentarios del [PR #1](https://github.com/reyalejandro/terraform-aws-iac/pull/1)). Es informativo: corre contra un Moto efímero y se descarta |
| Plan guardado y apply de ese archivo | En `main` se genera un plan nuevo en `plan.bin` y se aplica ese mismo archivo, sin volver a planificar en el medio. No es el plan revisado en el PR: con una cuenta real, el plan del PR se guardaría como artefacto y se aplicaría tras una aprobación (ver «Qué mejoraría») |
| Apply dirigido al bucket | Sólo contra Moto: repone las etiquetas que el emulador ignora al crear el bucket (ver «Qué salió mal») |
| [Prueba de humo](scripts/prueba-humo.sh) | Por API, no por el estado: VPC y bucket etiquetados, bucket privado y versionado, instancia sin IP pública y con IMDSv2, endpoint de S3 asociado a la tabla de rutas privada; y que el archivo de estado quedó en el bucket remoto |
| `plan -detailed-exitcode` | Idempotencia: después del apply no queda nada por cambiar |
| `destroy` | El entorno se puede borrar entero, sin restos; después el CI comprueba que el contenedor de Moto quedó apagado |
| Página con la evidencia | El último job publica la [página](https://reyalejandro.github.io/terraform-aws-iac/) junto con `evidencia.txt`: resultado, enlace a la corrida y la salida completa de `make todo` de esa misma corrida (también si falló) |

El CI ocupa el puerto 5000 antes de `make todo`, como AirPlay en una Mac, para comprobar que el inicio rápido no depende de él. En los PR desde un fork el plan queda en el log del job y no se comenta (el token es de sólo lectura).

## Estructura

```
modules/
  red/            VPC, subredes públicas y privadas, ruteo, endpoint de S3, grupo por defecto cerrado
  computo/        EC2 privada, grupo de seguridad, rol IAM de mínimo privilegio
  almacenamiento/ bucket S3 + tests/ con terraform test
envs/
  dev/  prod/     mismo código, distintos valores y estado propio
emulador.s3.tfbackend   backend apuntando a Moto (configuración parcial)
scripts/                preparar el emulador y prueba de humo
.terraform.lock.hcl     en envs/dev, envs/prod y modules/almacenamiento: proveedor AWS 6.74.0 con sus checksums
docs/decisiones.md      por qué Moto, por qué bloqueo nativo, por qué directorios y no workspaces, excepciones de Checkov
docs/paso-a-paso.md     cómo se arma el proyecto de 0 a 100
site/index.html         página en inglés; lee evidencia.txt, que escribe el CI
.github/workflows/terraform.yml   el pipeline: calidad, seguridad, plan en PR, make todo y página
```

## Paso a paso

Para reconstruir el proyecto desde cero (requisitos, orden de los archivos, comandos con su salida esperada, CI y página): [docs/paso-a-paso.md](docs/paso-a-paso.md). Resumen de lo que hace `make todo`:

1. `make emulador`: levanta Moto con Docker Compose (sólo en `127.0.0.1:5001`; el Makefile exporta `AWS_ENDPOINT_URL`, que usan el proveedor, el backend y la AWS CLI); `scripts/preparar-emulador.sh` comprueba que la AWS CLI sea 2.13 o superior, espera con curl a que responda, crea el bucket del estado con versionado, elige una AMI del emulador y escribe en `.ami.env` una sola línea, `export TF_VAR_ami_id=...` (los mensajes van a stderr).
2. `make init`: `terraform init -lockfile=readonly` con el backend S3 parcial (`emulador.s3.tfbackend`) y la clave `dev/terraform.tfstate`.
3. `make plan`: carga `.ami.env`, guarda el plan en `plan.bin` y una copia legible en `plan.txt` (la que el CI comenta en los PR).
4. `make apply`: aplica ese archivo (y el apply dirigido que repone las etiquetas del bucket en Moto).
5. `make humo`: `scripts/prueba-humo.sh` comprueba por la API de AWS lo creado, y `aws s3 ls` que el estado quedó en el bucket remoto.
6. `make sin-cambios`: `plan -detailed-exitcode`; sale con error si queda algo por cambiar.
7. `make destroy`: borra todo y apaga el emulador.

Otros comandos: `make lint` (formato, `validate` de los dos entornos y TFLint) y `make test` (`terraform test` del módulo de almacenamiento). `ENTORNO=prod make todo` usa prod (el CI corre el ciclo completo con dev; prod se planifica en cada pull request). No hace falta una cuenta de AWS ni gasta plata.

## Herramientas y metodologías

| Herramienta | Qué es | Qué hace en este proyecto | Para qué sirve |
|---|---|---|---|
| Terraform 1.17 | Herramienta de infraestructura como código de HashiCorp | Declara red, cómputo y almacenamiento; hace plan, apply y destroy | Infraestructura reproducible y revisable, no clics en la consola |
| Proveedor AWS 6.x | Plugin de Terraform que habla con las APIs de AWS | Crea VPC, EC2, IAM y S3 y agrega etiquetas por defecto (`default_tags`) | Un solo lugar para región y reglas de etiquetado |
| `terraform test` | Marco de pruebas incluido en Terraform | Prueba el módulo de almacenamiento con `mock_provider` (privado, versionado, cifrado, nombre válido) | Respuesta rápida sin crear nada ni credenciales |
| Archivo de bloqueo del proveedor | `.terraform.lock.hcl`, el lock de dependencias de Terraform | Fija el proveedor AWS en 6.74.0 con checksums para Linux, macOS y Windows; el CI y `make` inicializan con `-lockfile=readonly` | Mismo binario del proveedor en todos lados; una descarga alterada falla |
| Moto 5.2.6 | Emulador de AWS de código abierto | Lo levanta Docker Compose con `make emulador`, igual en local, en `main` y en el plan de los PR; imagen fijada por digest | Ciclo completo sin cuenta ni costo |
| TFLint 0.66.0 + reglas de AWS 0.50.0 | Linter de Terraform | Detecta tipos de instancia inválidos, argumentos obsoletos y declaraciones sin usar | Encuentra errores que `validate` no ve |
| Checkov | Escáner estático de seguridad para IaC | Corta el pipeline ante cualquier hallazgo salvo ocho excepciones documentadas: cinco en `.checkov.yaml` y tres en línea junto al recurso (CKV_AWS_19 y CKV_AWS_21 en el bucket, CKV_AWS_126 en la instancia) | Seguridad antes del merge |
| GitHub Actions | CI/CD de GitHub | Corre `make lint test`, Checkov, `make plan` de dev y prod en el PR y `make todo` en `main`, y publica la página; acciones fijadas por SHA | Todo cambio se verifica igual y solo |
| hashicorp/setup-terraform | Acción oficial que instala Terraform | Instala Terraform 1.17.2 en cada job, sin el wrapper de salida | La misma versión de Terraform en cada corrida |
| terraform-linters/setup-tflint | Acción que instala TFLint | Instala TFLint v0.66.0 (fijo, no «latest») | El resultado del lint no cambia solo con una versión nueva |
| bridgecrewio/checkov-action | Acción que corre Checkov | Escanea el repo con `.checkov.yaml` en el job de seguridad | El control de seguridad sin instalar Python a mano |
| actions/checkout | Acción oficial que clona el repo | Primer paso de cada job, con `persist-credentials: false` | Código en el runner sin dejar el token en `.git` |
| GitHub Environments | Destinos de despliegue con nombre y reglas de protección opcionales | `dev` en el job del ciclo completo y `github-pages` en el deploy de la página | Donde iría la aprobación obligatoria antes del apply en un proyecto real |
| actions/github-script | Acción que corre JavaScript contra la API de GitHub | Comenta el plan de dev y prod en el pull request (no en los PR desde un fork) | El revisor ve qué va a cambiar |
| AWS CLI | Cliente de línea de comandos de AWS | Prepara el bucket del estado y hace la prueba de humo; hace falta la 2.13 o superior | Verifica los recursos reales, no el estado de Terraform |
| Docker Engine | Motor de contenedores | Corre el contenedor de Moto (Compose lo necesita) | El emulador corre igual en cualquier máquina |
| Docker Compose | Herramienta para levantar contenedores desde un YAML | Levanta Moto en `127.0.0.1:5001` (configurable con `MOTO_PUERTO`) y lo apaga en `make destroy` | Un comando para tener el emulador |
| Make | Ejecutor de tareas | `make todo` encadena emulador, init, plan, apply, humo, sin cambios y destroy (destroy también si algo falla) | Un único punto de entrada, igual en local y en el CI |
| Bash | Intérprete de comandos | Scripts de preparación del emulador y de prueba de humo | Pegamento chico y portable |
| curl | Cliente HTTP de línea de comandos | Espera a que Moto responda en `/moto-api/` antes de usarlo | Evita la carrera entre levantar el contenedor y el primer pedido |
| Mermaid | Diagramas escritos como texto | Diagramas de arquitectura y pipeline de este README | Diagramas versionados con el código |
| GitHub Pages | Hosting estático desde un repositorio | Publica `site/` y `evidencia.txt` desde el último job de `terraform.yml`, con `actions/upload-pages-artifact` y `actions/deploy-pages` | Documentación pública y gratis que muestra el resultado real de la última corrida |

| Metodología o práctica | Cómo se aplica acá |
|---|---|
| Infraestructura como código | Todo está en archivos `.tf`; nada se crea a mano |
| Diseño modular (DRY) | Tres módulos que usan los dos entornos; los entornos sólo cambian `terraform.tfvars` |
| Aislamiento de entornos | Un directorio y una clave de estado por entorno, no workspaces (ver [decisiones](docs/decisiones.md)) |
| Shift-left / DevSecOps | Checkov y TFLint fallan el CI en el PR; cada excepción tiene su motivo escrito |
| Pirámide de pruebas | Unidad con proveedor simulado, integración completa contra el emulador y prueba de humo por API |
| Revisión del plan en el pull request | Cada PR recibe como comentario el plan de dev y de prod. Es informativo: corre contra un Moto efímero; en `main` se genera otro plan y se aplica ese archivo sin revisión en el medio |
| Idempotencia y detección de drift | `plan -detailed-exitcode` después del apply tiene que dar sin cambios |
| Mínimo privilegio y seguro por defecto | Instancia privada, IMDSv2, discos y bucket cifrados, sólo HTTPS, grupo por defecto cerrado, permisos mínimos en el CI |
| Entornos efímeros | Se crea y se destruye en cada corrida; `destroy` corre aunque falle un paso anterior |
| Registro de decisiones (ADR) | [docs/decisiones.md](docs/decisiones.md) explica Moto, bloqueo nativo, directorios por entorno y excepciones de Checkov |
| Fijación de la cadena de suministro | Acciones fijadas por SHA de commit; Terraform, TFLint y las reglas de AWS de TFLint por versión; la imagen de Moto por digest; el proveedor AWS por el archivo de bloqueo con checksums |

## En AWS real

El mismo código sirve: cambia sólo el archivo del backend (el bucket de estado de la cuenta) y `emulador = false`. Las credenciales en el pipeline no serían claves fijas sino **OIDC**: GitHub Actions asume un rol de IAM con un token de corta duración.

```yaml
permissions:
  id-token: write
  contents: read
steps:
  - uses: aws-actions/configure-aws-credentials@v4   # fijar por SHA
    with:
      role-to-assume: arn:aws:iam::<cuenta>:role/terraform-ci
      aws-region: us-east-1
```

El job de `apply` llevaría un *environment* de GitHub con aprobación obligatoria antes de producción.

## Qué salió mal y cómo lo resolví

- **LocalStack dejó de ser libre** (hoy pide cuenta y token). Lo cambié por Moto, que es de código abierto: ver [decisiones](docs/decisiones.md).
- **Checkov marcaba el bucket sin versionado ni cifrado**, aunque los tiene: busca esos bloques dentro de `aws_s3_bucket` y desde el proveedor 4 van en recursos separados. Los salteé sólo en ese recurso y con el motivo, porque `terraform test` y la prueba de humo ya los comprueban.
- **El apply quedaba reintentando la instancia EC2**: Moto 5.2.6 no implementa `MonitorInstances` (monitoreo detallado). Lo hice configurable con `monitoreo_detallado`, activado por defecto y apagado sólo cuando `emulador = true`; Checkov (CKV_AWS_126) lo saltea en ese recurso con el motivo.
- **El «inicio rápido» estaba roto y el CI no lo veía.** `preparar-emulador.sh` imprimía un mensaje con paréntesis en stdout, `make` lo guardaba en `.ami.env` junto con el `export` y el `. ./.ami.env` de plan, apply y destroy fallaba con un error de sintaxis. El CI no corría el Makefile, así que no lo detectó. Ahora el mensaje va a stderr y el job del ciclo completo corre literalmente `make todo`.
- **El plan de idempotencia mostraba cambios en el bucket**: el proveedor AWS 6.x manda las etiquetas dentro de `CreateBucket` (`CreateBucketConfiguration.Tags`) y Moto sólo lee de ese bloque la región, así que el bucket quedaba sin etiquetas. Contra el emulador, un `apply -target` al bucket las repone con `PutBucketTagging`, y la prueba de humo comprueba por API que el bucket tiene `GestionadoPor=terraform`. En AWS real ese paso no hace falta.

## Qué mejoraría

- Un balanceador de carga público delante del servidor privado y un NAT gateway para la salida.
- Logs de acceso del bucket y flow logs de la VPC (hoy salteados en Checkov por costo).
- Aplicar en `main` exactamente el plan revisado en el PR (guardarlo como artefacto y aplicarlo tras una aprobación del environment), en vez de generar uno nuevo.
- Correr el ciclo completo también con prod en el CI (hoy prod sólo se planifica en los PR).
- Estimación de costo en cada PR con Infracost.
- Tests de integración con Terratest para la red.
