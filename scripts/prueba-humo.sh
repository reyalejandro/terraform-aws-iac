#!/usr/bin/env bash
# Comprueba contra la API (no contra el estado de Terraform) que lo creado cumple lo que promete el código.
# Uso: scripts/prueba-humo.sh <carpeta del entorno>
set -euo pipefail
dir=${1:-envs/dev}
tf() { terraform -chdir="$dir" output -raw "$1"; }
vpc=$(tf vpc_id); bucket=$(tf bucket); instancia=$(tf instancia_id)
falla() { echo "FALLA: $*" >&2; exit 1; }

[ "$(aws ec2 describe-vpcs --vpc-ids "$vpc" --query 'Vpcs[0].Tags[?Key==`GestionadoPor`].Value' --output text)" = terraform ] \
  || falla "la VPC no tiene la etiqueta GestionadoPor=terraform"
[ "$(aws s3api get-bucket-tagging --bucket "$bucket" --query 'TagSet[?Key==`GestionadoPor`].Value' --output text)" = terraform ]   || falla "el bucket no tiene la etiqueta GestionadoPor=terraform"
[ "$(aws s3api get-bucket-versioning --bucket "$bucket" --query Status --output text)" = Enabled ] \
  || falla "el bucket no tiene versionado"
[ "$(aws s3api get-public-access-block --bucket "$bucket" --query 'PublicAccessBlockConfiguration.RestrictPublicBuckets' --output text)" = True ] \
  || falla "el bucket no bloquea el acceso público"
[ "$(aws ec2 describe-instances --instance-ids "$instancia" --query 'Reservations[0].Instances[0].MetadataOptions.HttpTokens' --output text)" = required ] \
  || falla "la instancia no exige IMDSv2"
[ "$(aws ec2 describe-instances --instance-ids "$instancia" --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)" = None ] \
  || falla "la instancia tiene IP pública"
subred=$(aws ec2 describe-instances --instance-ids "$instancia" --query 'Reservations[0].Instances[0].SubnetId' --output text)
tabla=$(aws ec2 describe-route-tables --filters "Name=association.subnet-id,Values=$subred" --query 'RouteTables[0].RouteTableId' --output text)
tablas_s3=$(aws ec2 describe-vpc-endpoints --filters "Name=vpc-id,Values=$vpc" \
  --query "VpcEndpoints[?VpcEndpointType=='Gateway' && ends_with(ServiceName, '.s3')].RouteTableIds[]" --output text)
grep -qw -- "$tabla" <<<"$tablas_s3" \
  || falla "la tabla de rutas de la subred privada ($tabla) no tiene el endpoint de S3"

echo "Prueba de humo OK: VPC y bucket etiquetados, bucket privado y versionado, instancia sin IP pública y con IMDSv2, endpoint de S3 para las subredes privadas."
