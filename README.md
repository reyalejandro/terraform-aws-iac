# Infraestructura en AWS con Terraform, probada de punta a punta en cada cambio

[![Terraform](https://github.com/reyalejandro/terraform-aws-iac/actions/workflows/terraform.yml/badge.svg)](https://github.com/reyalejandro/terraform-aws-iac/actions/workflows/terraform.yml)

Una red de dos zonas, un servidor de aplicación privado y un bucket de archivos en AWS, en módulos reutilizables y con dos entornos. El pipeline no sólo valida el código: en cada push a `main` crea la infraestructura contra un emulador de AWS, comprueba por API que quedó como promete el código, verifica que un segundo plan no tiene cambios y la destruye.

> **English summary.** Modular Terraform (network, compute, storage) with dev and prod environments, S3 remote state with native locking, `terraform test` unit tests with a mocked provider, TFLint and Checkov gates, the plan posted on every pull request, and on `main` a full apply → API smoke test → no-drift check → destroy cycle against Moto, an open-source AWS emulator. No cloud account or cost needed.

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
| [Prueba de humo](scripts/prueba-humo.sh) | Por API, no por el estado: bucket privado y versionado, instancia sin IP pública y con IMDSv2 |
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

## Correrlo

Con Docker, Terraform 1.10 o superior y la AWS CLI:

```bash
make todo     # levanta Moto, aplica dev, corre la prueba de humo y destruye
make lint     # formato y TFLint
make test     # terraform test del módulo de almacenamiento
```

No hace falta una cuenta de AWS ni gasta plata.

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

## Qué mejoraría

- Un balanceador de carga público delante del servidor privado y un NAT gateway para la salida.
- Logs de acceso del bucket y flow logs de la VPC (hoy salteados en Checkov por costo).
- Estimación de costo en cada PR con Infracost.
- Tests de integración con Terratest para la red.
