# Red de dos zonas: subredes públicas (salida a internet) y privadas (sin IP pública, con acceso a S3).
resource "aws_vpc" "this" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(var.tags, { Name = "${var.nombre}-vpc" })
}

# El grupo de seguridad por defecto queda sin reglas: nada usa el default por accidente.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.nombre}-default-cerrado" })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.nombre}-igw" })
}

resource "aws_subnet" "publica" {
  count             = length(var.zonas)
  vpc_id            = aws_vpc.this.id
  availability_zone = var.zonas[count.index]
  cidr_block        = cidrsubnet(var.cidr, 8, count.index)
  tags              = merge(var.tags, { Name = "${var.nombre}-publica-${count.index}", Tier = "publica" })
}

resource "aws_subnet" "privada" {
  count             = length(var.zonas)
  vpc_id            = aws_vpc.this.id
  availability_zone = var.zonas[count.index]
  cidr_block        = cidrsubnet(var.cidr, 8, count.index + 100)
  tags              = merge(var.tags, { Name = "${var.nombre}-privada-${count.index}", Tier = "privada" })
}

resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.nombre}-rt-publica" })
}

resource "aws_route" "salida_internet" {
  route_table_id         = aws_route_table.publica.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "publica" {
  count          = length(var.zonas)
  subnet_id      = aws_subnet.publica[count.index].id
  route_table_id = aws_route_table.publica.id
}

# Las subredes privadas no salen a internet (no hay NAT, que cuesta por hora), pero sí llegan a S3
# por un endpoint de tipo gateway, que es gratis: así el servidor privado alcanza su bucket.
resource "aws_route_table" "privada" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.nombre}-rt-privada" })
}

resource "aws_route_table_association" "privada" {
  count          = length(var.zonas)
  subnet_id      = aws_subnet.privada[count.index].id
  route_table_id = aws_route_table.privada.id
}

data "aws_region" "actual" {}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.actual.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.privada.id]
  tags              = merge(var.tags, { Name = "${var.nombre}-s3" })
}
