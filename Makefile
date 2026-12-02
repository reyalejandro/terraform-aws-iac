# Ciclo completo en tu máquina, contra Moto (no hace falta cuenta de AWS ni gasta plata).
# Requiere Docker con Compose, Terraform >= 1.10, la AWS CLI >= 2.13 y curl. El CI corre exactamente «make todo».
ENTORNO ?= dev
# Puerto local de Moto: 5001 porque en macOS 12+ AirPlay ocupa el 5000. Si está ocupado: make todo MOTO_PUERTO=5002
export MOTO_PUERTO ?= 5001
# El proveedor, el backend S3 y la AWS CLI toman el endpoint de esta variable
export AWS_ENDPOINT_URL = http://localhost:$(MOTO_PUERTO)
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

plan: init ## Guarda el plan en plan.bin y una copia legible en plan.txt (la que el CI comenta en los PR)
	$(CON_AMI) $(TF) plan -input=false -out=plan.bin
	$(TF) show -no-color plan.bin > envs/$(ENTORNO)/plan.txt

apply: plan
	$(TF) apply -input=false plan.bin
	# Moto ignora las etiquetas que el proveedor manda en CreateBucket: se reponen con un apply dirigido
	$(CON_AMI) $(TF) apply -input=false -auto-approve -target=module.almacenamiento.aws_s3_bucket.this

humo: ## Comprueba por API lo creado y que el estado quedó en el bucket remoto
	bash scripts/prueba-humo.sh envs/$(ENTORNO)
	aws s3 ls s3://tfstate-portfolio/$(ENTORNO)/terraform.tfstate

sin-cambios: ## Idempotencia: un segundo plan no tiene que proponer cambios (sale con 2 si los hay)
	$(CON_AMI) $(TF) plan -input=false -detailed-exitcode

destroy: ## Apaga Moto aunque terraform destroy falle (por ejemplo, si make todo falló antes del init)
	($(CON_AMI) $(TF) destroy -input=false -auto-approve) || { docker compose down; exit 1; }
	docker compose down

lint: ## Formato, validate de los dos entornos y TFLint (lo mismo que corre el CI)
	terraform fmt -check -recursive -diff
	for env in envs/*/; do terraform -chdir=$$env init -backend=false -input=false -lockfile=readonly && terraform -chdir=$$env validate || exit 1; done
	tflint --init && tflint --recursive --config "$(CURDIR)/.tflint.hcl"

test: ## terraform test del módulo de almacenamiento con proveedor simulado
	terraform -chdir=modules/almacenamiento init -backend=false -input=false -lockfile=readonly && terraform -chdir=modules/almacenamiento test

todo: ## Ciclo entero: crea, comprueba y destruye; destroy corre aunque falle un paso
	$(MAKE) apply humo sin-cambios || { $(MAKE) destroy; exit 1; }
	$(MAKE) destroy
