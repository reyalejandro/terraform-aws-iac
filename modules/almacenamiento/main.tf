# Bucket privado para los archivos de la app: versionado, cifrado, sin acceso público,
# sólo por HTTPS y con limpieza de versiones viejas para no pagar de más.

resource "aws_s3_bucket" "this" {
  # Falsos positivos de Checkov: el versionado y el cifrado se configuran en recursos separados (abajo), la forma
  # vigente desde el proveedor AWS 4; los comprueban tests/almacenamiento.tftest.hcl y scripts/prueba-humo.sh.
  #checkov:skip=CKV_AWS_21:Versionado en aws_s3_bucket_versioning
  #checkov:skip=CKV_AWS_19:Cifrado en aws_s3_bucket_server_side_encryption_configuration
  bucket        = var.nombre_bucket
  force_destroy = var.forzar_borrado
  tags          = var.tags
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    id     = "versiones-viejas"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = var.dias_versiones_viejas
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
  depends_on = [aws_s3_bucket_versioning.this]
}

data "aws_iam_policy_document" "solo_https" {
  statement {
    sid     = "SoloHTTPS"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.this.arn,
      "${aws_s3_bucket.this.arn}/*",
    ]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "this" {
  bucket     = aws_s3_bucket.this.id
  policy     = data.aws_iam_policy_document.solo_https.json
  depends_on = [aws_s3_bucket_public_access_block.this]
}
