variable "proyecto" {
  description = "Nombre del proyecto."
  type        = string
  default     = "portfolio"
}

variable "entorno" {
  description = "Nombre del entorno."
  type        = string
}

variable "region" {
  description = "Región de AWS."
  type        = string
  default     = "us-east-1"
}

variable "emulador" {
  description = "true cuando se apunta a Moto en lugar de AWS."
  type        = bool
  default     = false
}

variable "cidr" {
  description = "CIDR de la VPC."
  type        = string
}

variable "zonas" {
  description = "Zonas de disponibilidad."
  type        = list(string)
}

variable "ami_id" {
  description = "AMI del servidor."
  type        = string
}

variable "tipo_instancia" {
  description = "Tipo de instancia."
  type        = string
  default     = "t3.micro"
}

variable "sufijo_bucket" {
  description = "Sufijo para que el nombre del bucket sea único."
  type        = string
}

variable "dias_versiones_viejas" {
  description = "Días que se conservan las versiones viejas de los objetos."
  type        = number
  default     = 30
}

variable "forzar_borrado" {
  description = "Permite destruir el bucket con objetos (sólo entornos descartables)."
  type        = bool
  default     = false
}
