# Infraestructura en AWS con Terraform, probada de punta a punta en cada cambio

[![Terraform](https://github.com/reyalejandro/terraform-aws-iac/actions/workflows/terraform.yml/badge.svg)](https://github.com/reyalejandro/terraform-aws-iac/actions/workflows/terraform.yml)

Una red de dos zonas, un servidor de aplicación privado y un bucket de archivos en AWS, en módulos reutilizables y con dos entornos. El pipeline no sólo valida el código: en cada push a `main` crea la infraestructura contra un emulador de AWS, comprueba por API que quedó como promete el código, verifica que un segundo plan no tiene cambios y la destruye.

> **English summary.** Modular Terraform (network, compute, storage) with dev and prod environments, S3 remote state with native locking, `terraform test` unit tests with a mocked provider, TFLint and Checkov gates, the plan posted on every pull request, and on `main` a full apply → API smoke test → no-drift check → destroy cycle against Moto, an open-source AWS emulator. No cloud account or cost needed. **Project page (English): https://reyalejandro.github.io/terraform-aws-iac/**

## Qué resuelve

Crear infraestructura a mano en la consola no se puede revisar, repetir ni deshacer con seguridad. Acá todo está en código, cada cambio pasa por controles de calidad y seguridad, el revisor ve el plan antes de aprobar y el pipeline demuestra que el código realmente crea, cumple lo prometido y destruye la infraestructura, sin cuenta de AWS ni costo.

## Inicio rápido

Con Docker, Terraform 1.10 o superior, la AWS CLI y Make:

```bash
git clone https://github.com/reyalejandro/terraform-aws-iac && cd terraform-aws-iac && make todo
```

`make todo` levanta Moto, inicializa el estado remoto, aplica `dev`, corre la prueba de humo y destruye todo. Sin Docker se puede correr igual lo que no crea nada: `terraform fmt -check -recursive` y `make test` (pruebas con proveedor simulado).

## Arquitectura

```mermaid
flowchart TB
  subgraph VPC["VPC 10.10.0.0/16 · dos zonas"]
    subgraph Pub["Subredes públicas"]
      IGW["Internet Gateway"]
    end
    subgraph Priv["Subredes privadas"]
      EC2["EC2 app<br/>sin IP pública · IMDSv2<br/>disco cifrado"]
    end
    SG["Grupo de seguridad<br/>entra: puerto app desde la VPC<br/>sale: HTTPS"]
  end
  S3[("S3 archivos<br/>privado · versionado · cifrado<br/>sólo HTTPS")]
  ROL["Rol IAM<br/>sólo su bucket"]
  EC2 --- SG
  EC2 -- "perfil de instancia" --> ROL
  ROL -- "Get/Put/List" --> S3
  ESTADO[("S3 estado de Terraform<br/>versionado · bloqueo nativo")]
```

## El pipeline

```mermaid
flowchart LR
  PR["Pull request"] --> Q["calidad<br/>fmt · validate · terraform test · TFLint"]
  PR --> SEC["seguridad<br/>Checkov"]
  Q --> PL["plan dev y prod<br/>comentado en el PR"]
  SEC --> PL
  M["Push a main"] --> Q2["calidad + seguridad"]
  Q2 --> C["ciclo completo contra Moto<br/>apply → humo → sin cambios → destroy"]
```

| Paso | Qué asegura |
|---|---|
| `terraform fmt -check` y `validate` | Código legible y válido en los dos entornos |
| `terraform test` con `mock_provider` | Reglas del módulo de almacenamiento (privado, versionado, cifrado, nombre válido) sin crear nada |
| TFLint con el plugin de AWS | Errores que `validate` no ve (tipos de instancia inexistentes, argumentos obsoletos) |
| Checkov | Malas prácticas de seguridad; corta el pipeline, con excepciones documentadas |
| Plan en el PR | El revisor ve exactamente qué va a cambiar en dev y en prod antes de aprobar |
| Apply del plan guardado | Se aplica lo que se revisó, no un plan nuevo |
| Apply dirigido al bucket | Sólo contra Moto: repone las etiquetas que el emulador ignora al crear el bucket (ver «Qué salió mal») |
| [Prueba de humo](scripts/prueba-humo.sh) | Por API, no por el estado: VPC y bucket etiquetados, bucket privado y versionado, instancia sin IP pública y con IMDSv2 |
| `plan -detailed-exitcode` | Idempotencia: después del apply no queda nada por cambiar |
| `destroy` | El entorno se puede borrar entero, sin restos |

## Estructura

```
modules/
  red/            VPC, subredes públicas y privadas, ruteo, grupo por defecto cerrado
  computo/        EC2 privada, grupo de seguridad, rol IAM de mínimo privilegio
  almacenamiento/ bucket S3 + tests/ con terraform test
envs/
  dev/  prod/     mismo código, distintos valores y estado propio
emulador.s3.tfbackend   backend apuntando a Moto (configuración parcial)
scripts/                preparar el emulador y prueba de humo
docs/decisiones.md      por qué Moto, por qué bloqueo nativo, por qué directorios y no workspaces
```

## Paso a paso

1. `make emulador`: levanta Moto con Docker Compose (sólo en `127.0.0.1:5000`) y `scripts/preparar-emulador.sh` crea el bucket del estado con versionado y elige una AMI del emulador.
2. `make init`: `terraform init` con el backend S3 parcial (`emulador.s3.tfbackend`) y la clave `dev/terraform.tfstate`.
3. `make plan`: guarda el plan en `plan.bin`.
4. `make apply`: aplica ese plan guardado (y el apply dirigido que repone las etiquetas del bucket en Moto).
5. `make humo`: `scripts/prueba-humo.sh` comprueba por la API de AWS lo creado.
6. `make destroy`: borra todo y apaga el emulador.

Otros comandos: `make lint` (formato y TFLint) y `make test` (`terraform test` del módulo de almacenamiento). `ENTORNO=prod make todo` usa prod (el CI corre el ciclo completo con dev; prod se planifica en cada pull request). No hace falta una cuenta de AWS ni gasta plata.

## Herramientas y metodologías

| Herramienta | Qué es | Qué hace en este proyecto | Para qué sirve |
|---|---|---|---|
| Terraform 1.17 | Herramienta de infraestructura como código de HashiCorp | Declara red, cómputo y almacenamiento; hace plan, apply y destroy | Infraestructura reproducible y revisable, no clics en la consola |
| Proveedor AWS 6.x | Plugin de Terraform que habla con las APIs de AWS | Crea VPC, EC2, IAM y S3 y agrega etiquetas por defecto (`default_tags`) | Un solo lugar para región y reglas de etiquetado |
| `terraform test` | Marco de pruebas incluido en Terraform | Prueba el módulo de almacenamiento con `mock_provider` (privado, versionado, cifrado, nombre válido) | Respuesta rápida sin crear nada ni credenciales |
| Moto 5.2.6 | Emulador de AWS de código abierto | Corre como contenedor de servicio en el CI y con Docker Compose en local | Ciclo completo sin cuenta ni costo |
| TFLint + reglas de AWS | Linter de Terraform | Detecta tipos de instancia inválidos, argumentos obsoletos y declaraciones sin usar | Encuentra errores que `validate` no ve |
| Checkov | Escáner estático de seguridad para IaC | Corta el pipeline ante cualquier hallazgo salvo cinco excepciones documentadas | Seguridad antes del merge |
| GitHub Actions | CI/CD de GitHub | Corre calidad, seguridad, plan en el PR y ciclo completo; acciones fijadas por SHA | Todo cambio se verifica igual y solo |
| actions/github-script | Acción que corre JavaScript contra la API de GitHub | Comenta el plan de dev y prod en el pull request | El revisor ve qué va a cambiar |
| AWS CLI | Cliente de línea de comandos de AWS | Prepara el bucket del estado y hace la prueba de humo | Verifica los recursos reales, no el estado de Terraform |
| Docker Compose | Herramienta para levantar contenedores desde un YAML | Levanta Moto en local | Un comando para tener el emulador |
| Make | Ejecutor de tareas | `make todo` encadena emulador, init, plan, apply, humo y destroy | Un único punto de entrada |
| Bash | Intérprete de comandos | Scripts de preparación del emulador y de prueba de humo | Pegamento chico y portable |
| Mermaid | Diagramas escritos como texto | Diagramas de arquitectura y pipeline de este README | Diagramas versionados con el código |
| GitHub Pages | Hosting estático desde un repositorio | Publica `site/index.html` con `.github/workflows/pages.yml` | Documentación pública y gratis |

| Metodología o práctica | Cómo se aplica acá |
|---|---|
| Infraestructura como código | Todo está en archivos `.tf`; nada se crea a mano |
| Diseño modular (DRY) | Tres módulos que usan los dos entornos; los entornos sólo cambian `terraform.tfvars` |
| Aislamiento de entornos | Un directorio y una clave de estado por entorno, no workspaces (ver [decisiones](docs/decisiones.md)) |
| Shift-left / DevSecOps | Checkov y TFLint bloquean el merge; cada excepción tiene su motivo escrito |
| Pirámide de pruebas | Unidad con proveedor simulado, integración completa contra el emulador y prueba de humo por API |
| Revisión del plan en el pull request | El plan de dev y prod se comenta en cada PR; en `main` se aplica el plan guardado |
| Idempotencia y detección de drift | `plan -detailed-exitcode` después del apply tiene que dar sin cambios |
| Mínimo privilegio y seguro por defecto | Instancia privada, IMDSv2, discos y bucket cifrados, sólo HTTPS, grupo por defecto cerrado, permisos mínimos en el CI |
| Entornos efímeros | Se crea y se destruye en cada corrida; `destroy` corre aunque falle un paso anterior |
| Registro de decisiones (ADR) | [docs/decisiones.md](docs/decisiones.md) explica Moto, bloqueo nativo y directorios por entorno |
| Fijación de la cadena de suministro | Acciones de terceros fijadas por SHA de commit e imagen de Moto por versión |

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

- **LocalStack dejó de ser libre en marzo de 2026** (pide cuenta y token). Lo cambié por Moto, que es de código abierto: ver [decisiones](docs/decisiones.md).
- **Checkov marcaba el bucket sin versionado ni cifrado**, aunque los tiene: busca esos bloques dentro de `aws_s3_bucket` y desde el proveedor 4 van en recursos separados. Los salteé sólo en ese recurso y con el motivo, porque `terraform test` y la prueba de humo ya los comprueban.
- **El apply quedaba reintentando la instancia EC2**: Moto 5.2.6 no implementa `MonitorInstances` (monitoreo detallado). Lo hice configurable con `monitoreo_detallado`, activado por defecto y apagado sólo cuando `emulador = true`; Checkov (CKV_AWS_126) lo saltea en ese recurso con el motivo.
- **El plan de idempotencia mostraba cambios en el bucket**: el proveedor AWS 6.x manda las etiquetas dentro de `CreateBucket` (`CreateBucketConfiguration.Tags`) y Moto sólo lee de ese bloque la región, así que el bucket quedaba sin etiquetas. Contra el emulador, un `apply -target` al bucket las repone con `PutBucketTagging`, y la prueba de humo comprueba por API que el bucket tiene `GestionadoPor=terraform`. En AWS real ese paso no hace falta.

## Qué mejoraría

- Un balanceador de carga público delante del servidor privado y un NAT gateway para la salida.
- Logs de acceso del bucket y flow logs de la VPC (hoy salteados en Checkov por costo).
- Estimación de costo en cada PR con Infracost.
- Tests de integración con Terratest para la red.
