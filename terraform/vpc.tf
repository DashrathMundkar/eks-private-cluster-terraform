data "aws_availability_zones" "available" {}

locals {
  cluster_name = var.cluster_name
  azs          = slice(data.aws_availability_zones.available.names, 0, 2)

  tags = {
    Environment = "dev"
    Terraform   = "true"
  }
}

# ------------------------------
# EKS VPC
# ------------------------------
resource "aws_vpc" "eks_vpc" {
  cidr_block           = var.vpc_cidr_range
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags = {
    Name                                        = "${var.cluster_name}-vpc"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }
}

resource "aws_subnet" "private_subnet" {
  count             = 2
  vpc_id            = aws_vpc.eks_vpc.id
  cidr_block        = var.private_subnet_cidr[count.index]
  availability_zone = local.azs[count.index]

  tags = {
    Name                                        = "${var.cluster_name}-private-${count.index + 1}"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
    "kubernetes.io/role/internal-elb"           = "1"
  }
}

resource "aws_subnet" "public_subnet" {
  count                   = 2
  vpc_id                  = aws_vpc.eks_vpc.id
  cidr_block              = var.public_subnet_cidr[count.index]
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name                                        = "${var.cluster_name}-public-${count.index + 1}"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
    "kubernetes.io/role/elb"                    = "1"
  }
}
# -----------------------------------------------
# Deploy Internet Gateway, NAT, Elastic IP for NAT Gateway
# -----------------------------------------------
resource "aws_internet_gateway" "internet_gateway" {
  vpc_id = aws_vpc.eks_vpc.id

  tags = {
    Name = "${var.cluster_name}-igw"
  }
}

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name = "${var.cluster_name}-nat-eip"
  }
}

resource "aws_nat_gateway" "nat_gateway" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public_subnet[0].id
  tags = {
    Name = "${var.cluster_name}-nat"
  }
  depends_on = [aws_internet_gateway.internet_gateway]
}

# -----------------------------
# Route Tables
# -----------------------------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.eks_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.internet_gateway.id
  }

  tags = {
    Name = "${var.cluster_name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  count = 2

  subnet_id      = aws_subnet.public_subnet[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.eks_vpc.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat_gateway.id
  }

  tags = {
    Name = "${var.cluster_name}-private-rt"
  }
}

resource "aws_route_table_association" "private" {
  count = 2

  subnet_id      = aws_subnet.private_subnet[count.index].id
  route_table_id = aws_route_table.private.id
}

#--------------------------------
# VPC Peering between EKS VPC and Access VPC
#--------------------------------
resource "aws_vpc_peering_connection" "eks_access_peering" {
  vpc_id      = aws_vpc.eks_vpc.id
  peer_vpc_id = aws_vpc.access_vpc.id
  auto_accept = true

  tags = {
    Name = "${var.cluster_name}-eks-access-peering"
  }
}

# Allow DNS resolution of private names across the peering (both directions)
resource "aws_vpc_peering_connection_options" "eks_requester_options" {
  vpc_peering_connection_id = aws_vpc_peering_connection.eks_access_peering.id

  requester {
    allow_remote_vpc_dns_resolution = true
  }
}

resource "aws_vpc_peering_connection_options" "eks_accepter_options" {
  vpc_peering_connection_id = aws_vpc_peering_connection.eks_access_peering.id

  accepter {
    allow_remote_vpc_dns_resolution = true
  }
}

# Route from EKS VPC private route table to Access VPC over peering
resource "aws_route" "eks_private_to_access_vpc" {
  route_table_id            = aws_route_table.private.id
  destination_cidr_block    = var.access_vpc_cidr_range
  vpc_peering_connection_id = aws_vpc_peering_connection.eks_access_peering.id
}

# Route from EKS VPC public route table to Access VPC over peering
resource "aws_route" "eks_public_to_access_vpc" {
  route_table_id            = aws_route_table.public.id
  destination_cidr_block    = var.access_vpc_cidr_range
  vpc_peering_connection_id = aws_vpc_peering_connection.eks_access_peering.id
}


