terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  # Configuración parcial: el bucket, la clave y los endpoints llegan con -backend-config
  # (emulador.s3.tfbackend para Moto; en AWS real, un archivo con el bucket de estado de la cuenta).
  backend "s3" {}
}

provider "aws" {
  region = var.region

  # Con el emulador (Moto) no hay cuenta ni metadatos que validar; el endpoint llega por AWS_ENDPOINT_URL.
  skip_credentials_validation = var.emulador
  skip_requesting_account_id  = var.emulador
  skip_metadata_api_check     = var.emulador
  s3_use_path_style           = var.emulador

  default_tags {
    tags = {
      Proyecto      = var.proyecto
      Entorno       = var.entorno
      GestionadoPor = "terraform"
    }
  }
}
