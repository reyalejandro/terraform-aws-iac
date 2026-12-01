variable "nombre" {
  description = "Prefijo de los recursos (por ejemplo, app-dev)."
  type        = string
}

variable "cidr" {
  description = "Bloque CIDR de la VPC."
  type        = string
  validation {
    condition     = can(cidrnetmask(var.cidr))
    error_message = "cidr tiene que ser un bloque CIDR válido, por ejemplo 10.10.0.0/16."
  }
}

variable "zonas" {
  description = "Zonas de disponibilidad: una subred pública y una privada por zona."
  type        = list(string)
  validation {
    condition     = length(var.zonas) >= 2
    error_message = "Hacen falta al menos dos zonas para alta disponibilidad."
  }
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
