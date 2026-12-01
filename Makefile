# Ciclo completo en tu máquina, contra Moto (no hace falta cuenta de AWS ni gasta plata).
# Requiere Docker con Compose, Terraform >= 1.10, la AWS CLI y curl. El CI corre exactamente «make todo».
ENTORNO ?= dev
export AWS_ENDPOINT_URL ?= http://localhost:5000
export AWS_DEFAULT_REGION ?= us-east-1
export AWS_ACCESS_KEY_ID ?= emulador
export AWS_SECRET_ACCESS_KEY ?= emulador
export TF_VAR_emulador = true
TF = terraform -chdir=envs/$(ENTORNO)
# .ami.env tiene una sola línea: export TF_VAR_ami_id=... (la escribe scripts/preparar-emulador.sh)
CON_AMI = . ./.ami.env &&

.PHONY: emulador init plan apply humo sin-cambios destroy lint test todo

emulador: ## Levanta Moto y prepara el bucket del estado
	docker compose up -d
	bash scripts/preparar-emulador.sh > .ami.env

init: emulador
	$(TF) init -input=false -lockfile=readonly -reconfigure -backend-config=../../emulador.s3.tfbackend -backend-config="key=$(ENTORNO)/terraform.tfstate"

plan: init
	$(CON_AMI) $(TF) plan -input=false -out=plan.bin

apply: plan
	$(TF) apply -input=false plan.bin
	# Moto ignora las etiquetas que el proveedor manda en CreateBucket: se reponen con un apply dirigido
	$(CON_AMI) $(TF) apply -input=false -auto-approve -target=module.almacenamiento.aws_s3_bucket.this

humo: ## Comprueba por API lo creado y que el estado quedó en el bucket remoto
	bash scripts/prueba-humo.sh envs/$(ENTORNO)
	aws s3 ls s3://tfstate-portfolio/$(ENTORNO)/terraform.tfstate

sin-cambios: ## Idempotencia: un segundo plan no tiene que proponer cambios (sale con 2 si los hay)
	$(CON_AMI) $(TF) plan -input=false -detailed-exitcode

destroy:
	$(CON_AMI) $(TF) destroy -input=false -auto-approve
	docker compose down

lint:
	terraform fmt -check -recursive
	tflint --init && tflint --recursive --config "$(CURDIR)/.tflint.hcl"

test:
	terraform -chdir=modules/almacenamiento init -backend=false -lockfile=readonly && terraform -chdir=modules/almacenamiento test

todo: ## Ciclo entero: crea, comprueba y destruye; destroy corre aunque falle un paso
	$(MAKE) apply humo sin-cambios || { $(MAKE) destroy; exit 1; }
	$(MAKE) destroy
