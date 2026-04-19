data "aws_caller_identity" "current" {}

module "security" {
  source      = "../../../modules/security"
  name_prefix = local.name_prefix
  tags        = local.default_tags
}

module "network" {
  source                    = "../../../modules/network"
  name_prefix               = local.name_prefix
  vpc_cidr                  = local.vpc_cidr
  azs                       = local.azs
  public_subnet_cidrs       = local.public_subnet_cidrs
  private_app_subnet_cidrs  = local.private_app_subnet_cidrs
  private_data_subnet_cidrs = local.private_data_subnet_cidrs
  tags                      = local.default_tags
}

module "eks" {
  source                       = "../../../modules/eks"
  cluster_name                 = local.name_prefix
  vpc_id                       = module.network.vpc_id
  private_subnet_ids           = module.network.private_app_subnet_ids
  kms_key_arn                  = module.security.kms_key_arns["eks"]
  endpoint_public_access_cidrs = var.corp_cidrs
  cluster_admin_role_arns      = var.cluster_admin_role_arns

  system_node_group = {
    instance_types = ["m6i.large"]
    desired_size   = 2
    min_size       = 2
    max_size       = 4
    disk_size_gb   = 50
  }

  tags = local.default_tags
}

module "eks_platform" {
  source                        = "../../../modules/eks-platform"
  cluster_name                  = module.eks.cluster_name
  cluster_endpoint              = module.eks.cluster_endpoint
  cluster_certificate_authority = module.eks.cluster_certificate_authority
  oidc_provider_arn             = module.eks.oidc_provider_arn
  oidc_provider_url             = module.eks.oidc_provider_url
  node_iam_role_name            = module.eks.node_iam_role_name
  node_iam_role_arn             = module.eks.node_iam_role_arn
  vpc_id                        = module.network.vpc_id
  region                        = local.region
  argocd_host                   = "argocd.${local.domain_name}"
  tags                          = local.default_tags
}

module "aurora_main" {
  source                     = "../../../modules/data-aurora"
  name                       = "${local.name_prefix}-main"
  vpc_id                     = module.network.vpc_id
  subnet_ids                 = module.network.private_data_subnet_ids
  allowed_security_group_ids = [module.eks.cluster_security_group_id]
  kms_key_arn                = module.security.kms_key_arns["rds"]
  instance_class             = "db.r6g.large"
  reader_count               = 1
  deletion_protection        = false
  tags                       = local.default_tags
}

module "redis" {
  source                     = "../../../modules/data-redis"
  name                       = "${local.name_prefix}-redis"
  vpc_id                     = module.network.vpc_id
  subnet_ids                 = module.network.private_data_subnet_ids
  allowed_security_group_ids = [module.eks.cluster_security_group_id]
  kms_key_arn                = module.security.kms_key_arns["rds"]
  node_type                  = "cache.t4g.medium"
  num_shards                 = 1
  replicas_per_shard         = 1
  tags                       = local.default_tags
}

module "observability" {
  source            = "../../../modules/observability"
  name_prefix       = local.name_prefix
  cluster_name      = module.eks.cluster_name
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  kms_key_arn       = module.security.kms_key_arns["logs"]
  tags              = local.default_tags
}
