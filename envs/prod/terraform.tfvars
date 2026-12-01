entorno               = "prod"
cidr                  = "10.20.0.0/16"
zonas                 = ["us-east-1a", "us-east-1b", "us-east-1c"]
tipo_instancia        = "t3.small"
sufijo_bucket         = "c3d4"
dias_versiones_viejas = 90
forzar_borrado        = false # en prod nunca se borra un bucket con datos
