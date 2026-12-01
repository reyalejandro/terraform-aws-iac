output "vpc_id" {
  description = "VPC del entorno."
  value       = module.red.vpc_id
}

output "bucket" {
  description = "Bucket de archivos."
  value       = module.almacenamiento.bucket_id
}

output "instancia_id" {
  description = "Servidor de aplicación."
  value       = module.computo.instancia_id
}
