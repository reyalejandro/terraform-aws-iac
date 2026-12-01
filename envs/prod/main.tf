module "red" {
  source = "../../modules/red"
  nombre = local.nombre
  cidr   = var.cidr
  zonas  = var.zonas
}

module "almacenamiento" {
  source                = "../../modules/almacenamiento"
  nombre_bucket         = "${local.nombre}-archivos-${var.sufijo_bucket}"
  dias_versiones_viejas = var.dias_versiones_viejas
  forzar_borrado        = var.forzar_borrado
}

module "computo" {
  source         = "../../modules/computo"
  nombre         = local.nombre
  vpc_id         = module.red.vpc_id
  cidr_vpc       = var.cidr
  subnet_id      = module.red.subredes_privadas[0]
  ami_id         = var.ami_id
  tipo_instancia = var.tipo_instancia
  bucket_arn     = module.almacenamiento.bucket_arn

  # Moto no implementa el monitoreo detallado de EC2; en AWS real queda activado
  monitoreo_detallado = !var.emulador
}

locals {
  nombre = "${var.proyecto}-${var.entorno}"
}
