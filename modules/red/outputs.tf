output "vpc_id" {
  description = "ID de la VPC."
  value       = aws_vpc.this.id
}

output "subredes_publicas" {
  description = "IDs de las subredes públicas."
  value       = aws_subnet.publica[*].id
}

output "subredes_privadas" {
  description = "IDs de las subredes privadas."
  value       = aws_subnet.privada[*].id
}
