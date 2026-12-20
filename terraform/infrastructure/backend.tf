terraform {
  backend "s3" {
    key          = "infrastructure/terraform.tfstate"
    use_lockfile = true
  }
}
