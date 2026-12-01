output "instancia_id" {
  description = "ID de la instancia."
  value       = aws_instance.app.id
}

output "ip_privada" {
  description = "IP privada del servidor."
  value       = aws_instance.app.private_ip
}

output "rol_arn" {
  description = "ARN del rol de IAM del servidor."
  value       = aws_iam_role.app.arn
}
