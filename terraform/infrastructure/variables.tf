variable "region" {
  description = "AWS Region for the infrastructure."
  type        = string
}

variable "instance_type" {
  description = "Instance type for the EC2 instances."
  type        = string
}

variable "key_name" {
  description = "Name of an existing EC2 key pair in the selected Region."
  type        = string
}

variable "admin_ssh_cidr" {
  description = "IPv4 CIDR allowed to SSH to the public EC2 instance."
  type        = string
}
