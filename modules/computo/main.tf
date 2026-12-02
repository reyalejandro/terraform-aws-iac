# Servidor de aplicación en una subred privada: sin IP pública, disco cifrado, IMDSv2 obligatorio
# y un rol de IAM que sólo puede leer y escribir en su bucket (mínimo privilegio).

resource "aws_security_group" "app" {
  name        = "${var.nombre}-app"
  description = "Trafico de la aplicacion: entra solo desde la VPC, sale a HTTPS"
  vpc_id      = var.vpc_id
  tags        = var.tags
}

resource "aws_vpc_security_group_ingress_rule" "http_interno" {
  security_group_id = aws_security_group.app.id
  description       = "HTTP desde la VPC (balanceador o servicios internos)"
  cidr_ipv4         = var.cidr_vpc
  from_port         = var.puerto
  to_port           = var.puerto
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "https_salida" {
  security_group_id = aws_security_group.app.id
  description       = "HTTPS saliente: S3 por el endpoint de la VPC (internet necesitaria un NAT)"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}

data "aws_iam_policy_document" "asumir_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app" {
  name               = "${var.nombre}-app"
  assume_role_policy = data.aws_iam_policy_document.asumir_ec2.json
  tags               = var.tags
}

data "aws_iam_policy_document" "bucket" {
  statement {
    sid       = "ListarSoloSuBucket"
    actions   = ["s3:ListBucket"]
    resources = [var.bucket_arn]
  }
  statement {
    sid       = "LeerYEscribirObjetos"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${var.bucket_arn}/*"]
  }
}

resource "aws_iam_role_policy" "bucket" {
  name   = "acceso-a-su-bucket"
  role   = aws_iam_role.app.id
  policy = data.aws_iam_policy_document.bucket.json
}

resource "aws_iam_instance_profile" "app" {
  name = "${var.nombre}-app"
  role = aws_iam_role.app.name
}

resource "aws_instance" "app" {
  #checkov:skip=CKV_AWS_126:Monitoreo detallado activado por defecto (var.monitoreo_detallado); sólo se apaga contra Moto, que no implementa MonitorInstances
  ami                    = var.ami_id
  instance_type          = var.tipo_instancia
  subnet_id              = var.subnet_id
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.app.name
  monitoring             = var.monitoreo_detallado
  ebs_optimized          = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # IMDSv2: evita el robo de credenciales por SSRF
  }

  root_block_device {
    encrypted   = true
    volume_size = 20
    volume_type = "gp3"
  }

  tags = merge(var.tags, { Name = "${var.nombre}-app" })
}
