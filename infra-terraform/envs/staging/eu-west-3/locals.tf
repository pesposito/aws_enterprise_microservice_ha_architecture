locals {
  project     = "mshop"
  env         = "staging"
  region      = "eu-west-3"
  region_slug = "euw3"
  name_prefix = "${local.project}-${local.env}-${local.region_slug}"

  azs = ["eu-west-3a", "eu-west-3b", "eu-west-3c"]

  vpc_cidr                  = "10.10.0.0/16"
  public_subnet_cidrs       = ["10.10.0.0/24", "10.10.1.0/24", "10.10.2.0/24"]
  private_app_subnet_cidrs  = ["10.10.16.0/20", "10.10.32.0/20", "10.10.48.0/20"]
  private_data_subnet_cidrs = ["10.10.64.0/22", "10.10.68.0/22", "10.10.72.0/22"]

  default_tags = {
    Project    = local.project
    Env        = local.env
    Region     = local.region
    Owner      = "platform-team"
    CostCenter = "CC-PLATFORM-001"
    ManagedBy  = "terraform"
  }

  domain_name = "staging.mshop.example.com"
}
