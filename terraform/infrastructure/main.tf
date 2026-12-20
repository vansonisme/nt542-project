locals {
  vpc_cidr = "10.0.0.0/16"
}

module "vpc" {
  source     = "./modules/vpc"
  cidr_block = local.vpc_cidr
}

module "sg_public" {
  source  = "./modules/sg"
  sg_name = "ec2-public"
  vpc_id  = module.vpc.vpc_id

  ingress_rules = {
    http = {
      ip_protocol = "tcp"
      from_port   = 80
      to_port     = 80
      cidr_ipv4   = "0.0.0.0/0"
    }

    https = {
      ip_protocol = "tcp"
      from_port   = 443
      to_port     = 443
      cidr_ipv4   = "0.0.0.0/0"
    }
     
    ssh = {
      ip_protocol = "tcp"
      from_port   = 22
      to_port     = 22
      cidr_ipv4   = var.admin_ssh_cidr
    }

    k3s = {
      ip_protocol = "tcp"
      from_port   = 6443
      to_port     = 6443
      cidr_ipv4   = var.admin_ssh_cidr
    }
  }
}

module "sg_private" {
  source  = "./modules/sg"
  sg_name = "ec2-private"
  vpc_id  = module.vpc.vpc_id

  ingress_rules = {
    http = {
      ip_protocol = "tcp"
      from_port   = 80
      to_port     = 80
      cidr_ipv4   = local.vpc_cidr
    }

    ssh = {
      ip_protocol = "tcp"
      from_port   = 22
      to_port     = 22
      cidr_ipv4   = local.vpc_cidr
    }
  }
}

module "ec2" {
  source = "./modules/ec2"

  for_each = {
    public    = "public"
    private-1 = "private"
    private-2 = "private"
  }

  ec2_name      = each.key
  subnet_id     = each.value == "public" ? module.vpc.public_subnet_id : module.vpc.private_subnet_id
  sg_ids        = [each.value == "public" ? module.sg_public.sg_id : module.sg_private.sg_id]
  ami           = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type = var.instance_type
  key_name      = var.key_name
}


