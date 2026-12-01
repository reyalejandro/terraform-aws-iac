#!/usr/bin/env bash
# Deja listo Moto para Terraform: espera a que responda, crea el bucket del estado remoto con versionado
# y elige una AMI de las que trae el emulador. Exporta TF_VAR_ami_id (en GitHub Actions, por GITHUB_ENV).
set -euo pipefail
: "${AWS_ENDPOINT_URL:=http://localhost:5000}"
export AWS_ENDPOINT_URL AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-emulador}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-emulador}"

for i in $(seq 1 30); do
  curl -fsS -o /dev/null "${AWS_ENDPOINT_URL}/moto-api/" && break
  [ "$i" = 30 ] && { echo "Moto no respondió en ${AWS_ENDPOINT_URL}" >&2; exit 1; }
  sleep 1
done

aws s3api create-bucket --bucket tfstate-portfolio >/dev/null 2>&1 || true
aws s3api put-bucket-versioning --bucket tfstate-portfolio --versioning-configuration Status=Enabled

ami=$(aws ec2 describe-images --query 'Images[0].ImageId' --output text)
echo "Estado remoto listo (s3://tfstate-portfolio) · AMI del emulador: ${ami}"
if [ -n "${GITHUB_ENV:-}" ]; then echo "TF_VAR_ami_id=${ami}" >> "$GITHUB_ENV"; else echo "export TF_VAR_ami_id=${ami}"; fi
