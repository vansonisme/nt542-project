output "ec2_public_ip" {
  description = "Public IPv4 address of the public EC2 instance."
  value       = module.ec2["public"].public_ip
}

output "ec2_private_ips" {
  description = "Private IPv4 addresses of the two private EC2 instances."
  value = {
    private-1 = module.ec2["private-1"].private_ip
    private-2 = module.ec2["private-2"].private_ip
  }
}
