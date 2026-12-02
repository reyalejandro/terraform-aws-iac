#!/usr/bin/env bash
# Deja listo Moto para Terraform: espera a que responda, crea el bucket del estado remoto con versionado
# y elige una AMI de las que trae el emulador. Por stdout sale SÓLO «export TF_VAR_ami_id=...» (make lo guarda
# en .ami.env y lo carga con «.»); los mensajes van a stderr. Lo llama «make emulador», que exporta el endpoint.
set -euo pipefail
: "${AWS_ENDPOINT_URL:?falta AWS_ENDPOINT_URL: usá make emulador}"

# Antes de la 2.13 la AWS CLI ignora AWS_ENDPOINT_URL y estos comandos irían a AWS real.
IFS=./ read -r _ mayor menor _ <<<"$(aws --version 2>&1)"
[ $((mayor * 1000 + menor)) -ge 2013 ] || { echo "Hace falta la AWS CLI 2.13 o superior (hay $(aws --version 2>&1))" >&2; exit 1; }

for i in $(seq 1 30); do
  curl -fsS -o /dev/null "${AWS_ENDPOINT_URL}/moto-api/" && break
  [ "$i" = 30 ] && { echo "Moto no respondió en ${AWS_ENDPOINT_URL}" >&2; exit 1; }
  sleep 1
done

aws s3api create-bucket --bucket tfstate-portfolio >/dev/null 2>&1 || true
aws s3api put-bucket-versioning --bucket tfstate-portfolio --versioning-configuration Status=Enabled

ami=$(aws ec2 describe-images --query 'Images[0].ImageId' --output text)
echo "Estado remoto listo (s3://tfstate-portfolio) · AMI del emulador: ${ami}" >&2
echo "export TF_VAR_ami_id=${ami}"
