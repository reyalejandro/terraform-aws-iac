# Red de dos zonas: subredes públicas (salida a internet) y privadas (sin IP pública).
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
