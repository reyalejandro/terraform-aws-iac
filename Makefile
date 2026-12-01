# Ciclo completo en tu máquina, contra Moto (no hace falta cuenta de AWS ni gasta plata).
# Requiere Docker, Terraform >= 1.10 y la AWS CLI.
ENTORNO ?= dev
export AWS_ENDPOINT_URL ?= http://localhost:5000
export AWS_DEFAULT_REGION ?= us-east-1
export AWS_ACCESS_KEY_ID ?= emulador
export AWS_SECRET_ACCESS_KEY ?= emulador
export TF_VAR_emulador = true
TF = terraform -chdir=envs/$(ENTORNO)

.PHONY: emulador init plan apply humo destroy lint test todo

emulador: ## Levanta Moto y prepara el bucket del estado
	docker compose up -d
	bash scripts/preparar-emulador.sh > .ami.env

init: emulador
	$(TF) init -input=false -reconfigure -backend-config=../../emulador.s3.tfbackend -backend-config="key=$(ENTORNO)/terraform.tfstate"

plan: init
	. ./.ami.env && $(TF) plan -out=plan.bin

apply: plan
	$(TF) apply plan.bin
	# Moto ignora las etiquetas que el proveedor manda en CreateBucket: se reponen con un apply dirigido
	. ./.ami.env && $(TF) apply -auto-approve -target=module.almacenamiento.aws_s3_bucket.this

humo:
	bash scripts/prueba-humo.sh envs/$(ENTORNO)

destroy:
	. ./.ami.env && $(TF) destroy -auto-approve
	docker compose down

lint:
	terraform fmt -check -recursive
	tflint --init && tflint --recursive --config "$(CURDIR)/.tflint.hcl"

test:
	terraform -chdir=modules/almacenamiento init -backend=false && terraform -chdir=modules/almacenamiento test

todo: apply humo destroy ## Ciclo entero: crea, comprueba y destruye
