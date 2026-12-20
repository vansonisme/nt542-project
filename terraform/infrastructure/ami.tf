data "aws_ec2_instance_type" "selected" {
  instance_type = var.instance_type
}

locals {
  ubuntu_architecture = contains(
    data.aws_ec2_instance_type.selected.supported_architectures,
    "x86_64"
  ) ? "amd64" : "arm64"
}

data "aws_ssm_parameter" "ubuntu_ami" {
  name = "/aws/service/canonical/ubuntu/server/noble/stable/current/${local.ubuntu_architecture}/hvm/ebs-gp3/ami-id"
}
