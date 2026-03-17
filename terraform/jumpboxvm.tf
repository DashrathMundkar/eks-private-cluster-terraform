resource "aws_vpc" "access_vpc" {
  cidr_block           = var.access_vpc_cidr_range
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name                                        = "${var.cluster_name}-access-vpc"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }
}

resource "aws_subnet" "access_subnet" {
  count                   = 2
  vpc_id                  = aws_vpc.access_vpc.id
  cidr_block              = var.access_subnet_cidr[count.index]
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name                                        = "${var.cluster_name}-access-subnet-${count.index + 1}"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
    "kubernetes.io/role/elb"                    = "1"
  }
}

resource "aws_internet_gateway" "access_igw" {
  vpc_id = aws_vpc.access_vpc.id

  tags = {
    Name = "${var.cluster_name}-access-igw"
  }
}

resource "aws_route_table" "access_public" {
  vpc_id = aws_vpc.access_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.access_igw.id
  }

  tags = {
    Name = "${var.cluster_name}-access-public-rt"
  }
}

resource "aws_route_table_association" "access_public" {
  count = 2

  subnet_id      = aws_subnet.access_subnet[count.index].id
  route_table_id = aws_route_table.access_public.id
}

# Route from Access VPC to EKS VPC over peering
resource "aws_route" "access_to_eks_vpc" {
  route_table_id            = aws_route_table.access_public.id
  destination_cidr_block    = var.vpc_cidr_range
  vpc_peering_connection_id = aws_vpc_peering_connection.eks_access_peering.id
}


resource "aws_security_group" "bastion" {
  name        = "${var.cluster_name}-bastion-sg"
  description = "Security group for bastion host"
  vpc_id      = aws_vpc.access_vpc.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["62.216.209.112/32"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_key_pair" "bastion_key" {
  key_name   = "eks-bastion-key"
  public_key = file(var.public_key_path)
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-focal-20.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_iam_role" "bastion_role" {
  name = "${var.cluster_name}-bastion-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "bastion_profile" {
  name = "${var.cluster_name}-bastion-profile"
  role = aws_iam_role.bastion_role.name
}

resource "aws_instance" "bastion" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.access_subnet[0].id
  key_name                    = aws_key_pair.bastion_key.key_name
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.bastion.id]
  iam_instance_profile        = aws_iam_instance_profile.bastion_profile.name

  tags = {
    Name = "${var.cluster_name}-bastion"
  }
}
