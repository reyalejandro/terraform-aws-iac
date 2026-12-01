variable "nombre" {
  description = "Prefijo de los recursos."
  type        = string
}

variable "vpc_id" {
  description = "VPC donde va el servidor."
  type        = string
}

variable "cidr_vpc" {
  description = "CIDR de la VPC: único origen permitido para el puerto de la app."
  type        = string
}

variable "subnet_id" {
  description = "Subred privada del servidor."
  type        = string
}

variable "ami_id" {
  description = "AMI del servidor (en AWS real, la última Amazon Linux desde SSM)."
  type        = string
}

variable "tipo_instancia" {
  description = "Tipo de instancia EC2."
  type        = string
  default     = "t3.micro"
}

variable "puerto" {
  description = "Puerto de la aplicación."
  type        = number
  default     = 8080
}

variable "monitoreo_detallado" {
  description = "Métricas de CloudWatch cada 1 minuto. Moto no implementa MonitorInstances: se apaga sólo contra el emulador."
  type        = bool
  default     = true
}

variable "bucket_arn" {
  description = "ARN del bucket al que el servidor puede leer y escribir."
  type        = string
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
