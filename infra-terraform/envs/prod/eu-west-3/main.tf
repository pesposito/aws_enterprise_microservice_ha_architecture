data "aws_caller_identity" "current" {}

# ---------------- Security (KMS, GuardDuty, Security Hub) ----------------
module "security" {
  source = "../../../modules/security"

  name_prefix         = local.name_prefix
  enable_guardduty    = true
  enable_security_hub = true
  tags                = local.default_tags
}

# ---------------- Network (VPC, subnets, NAT, endpoints) ----------------
module "network" {
  source = "../../../modules/network"

  name_prefix               = local.name_prefix
  vpc_cidr                  = local.vpc_cidr
  azs                       = local.azs
  public_subnet_cidrs       = local.public_subnet_cidrs
  private_app_subnet_cidrs  = local.private_app_subnet_cidrs
  private_data_subnet_cidrs = local.private_data_subnet_cidrs
  enable_flow_logs          = true
  tags                      = local.default_tags
}

# ---------------- EKS cluster ----------------
module "eks" {
  source = "../../../modules/eks"

  cluster_name                 = local.name_prefix
  kubernetes_version           = "1.31"
  vpc_id                       = module.network.vpc_id
  private_subnet_ids           = module.network.private_app_subnet_ids
  public_subnet_ids            = module.network.public_subnet_ids
  kms_key_arn                  = module.security.kms_key_arns["eks"]
  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.corp_cidrs
  cluster_admin_role_arns      = var.cluster_admin_role_arns

  system_node_group = {
    instance_types = ["m6i.large"]
    desired_size   = 3
    min_size       = 3
    max_size       = 6
    disk_size_gb   = 50
  }

  tags = local.default_tags
}

# ---------------- EKS platform (Karpenter, ALB controller, ArgoCD, Istio, ESO, ExternalDNS) ----------------
module "eks_platform" {
  source = "../../../modules/eks-platform"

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
  argocd_admin_password_bcrypt  = var.argocd_admin_password_bcrypt

  tags = local.default_tags
}

# ---------------- Aurora PostgreSQL ----------------
module "aurora_main" {
  source = "../../../modules/data-aurora"

  name                       = "${local.name_prefix}-main"
  vpc_id                     = module.network.vpc_id
  subnet_ids                 = module.network.private_data_subnet_ids
  allowed_security_group_ids = [module.eks.cluster_security_group_id]
  kms_key_arn                = module.security.kms_key_arns["rds"]
  instance_class             = "db.r6g.xlarge"
  reader_count               = 2
  deletion_protection        = true

  tags = local.default_tags
}

# ---------------- ElastiCache Redis ----------------
module "redis" {
  source = "../../../modules/data-redis"

  name                       = "${local.name_prefix}-redis"
  vpc_id                     = module.network.vpc_id
  subnet_ids                 = module.network.private_data_subnet_ids
  allowed_security_group_ids = [module.eks.cluster_security_group_id]
  kms_key_arn                = module.security.kms_key_arns["rds"]
  node_type                  = "cache.r7g.large"
  num_shards                 = 3
  replicas_per_shard         = 2

  tags = local.default_tags
}

# ---------------- Observability (AMP, AMG, log groups) ----------------
module "observability" {
  source = "../../../modules/observability"

  name_prefix       = local.name_prefix
  cluster_name      = module.eks.cluster_name
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  kms_key_arn       = module.security.kms_key_arns["logs"]

  tags = local.default_tags
}

# ---------------- Edge (Route53 + CloudFront + WAF + ACM) ----------------
# Note: public ALB DNS name is resolved after ingress is deployed via ArgoCD/Helm.
# In production, either use a data source once it exists, or wire a static NLB.
module "edge" {
  source = "../../../modules/edge"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  name_prefix           = local.name_prefix
  domain_name           = local.domain_name
  origin_alb_dns_name   = var.public_alb_dns_name
  waf_rate_limit        = 2000
  geo_blocked_countries = []

  tags = local.default_tags
}
