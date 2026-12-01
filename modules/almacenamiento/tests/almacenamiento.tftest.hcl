# Prueba de unidad del módulo con un proveedor simulado: no crea nada ni necesita credenciales.
mock_provider "aws" {}

variables {
  nombre_bucket = "app-prueba-archivos"
}

run "bucket_privado_versionado_y_cifrado" {
  command = plan

  assert {
    condition     = aws_s3_bucket_public_access_block.this.block_public_acls && aws_s3_bucket_public_access_block.this.restrict_public_buckets
    error_message = "El bucket tiene que bloquear el acceso público."
  }

  assert {
    condition     = aws_s3_bucket_versioning.this.versioning_configuration[0].status == "Enabled"
    error_message = "El versionado tiene que estar activo."
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "El bucket tiene que estar cifrado."
  }

  assert {
    condition     = aws_s3_bucket.this.force_destroy == false
    error_message = "Por defecto no se tiene que poder borrar un bucket con objetos."
  }
}

run "nombre_invalido_se_rechaza" {
  command = plan

  variables {
    nombre_bucket = "Nombre_Con_Mayusculas"
  }

  expect_failures = [var.nombre_bucket]
}
