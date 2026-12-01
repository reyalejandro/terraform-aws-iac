variable "nombre_bucket" {
  description = "Nombre global del bucket."
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.nombre_bucket))
    error_message = "El nombre del bucket tiene que tener entre 3 y 63 caracteres: minúsculas, números, puntos y guiones."
  }
}

variable "dias_versiones_viejas" {
  description = "Días que se conservan las versiones reemplazadas de cada objeto."
  type        = number
  default     = 30
}

variable "forzar_borrado" {
  description = "Permite destruir el bucket aunque tenga objetos (sólo en entornos descartables)."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
