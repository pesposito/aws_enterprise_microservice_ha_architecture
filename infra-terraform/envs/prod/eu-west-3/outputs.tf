output "vpc_id" { value = module.network.vpc_id }
output "private_app_subnets" { value = module.network.private_app_subnet_ids }
output "private_data_subnets" { value = module.network.private_data_subnet_ids }

output "cluster_name" { value = module.eks.cluster_name }
output "cluster_endpoint" { value = module.eks.cluster_endpoint }
output "oidc_provider_arn" { value = module.eks.oidc_provider_arn }

output "aurora_proxy_endpoint" { value = module.aurora_main.proxy_endpoint }
output "aurora_secret_arn" { value = module.aurora_main.master_secret_arn }

output "redis_endpoint" { value = module.redis.configuration_endpoint }

output "prometheus_endpoint" { value = module.observability.prometheus_endpoint }
output "grafana_endpoint" { value = module.observability.grafana_endpoint }

output "cloudfront_domain" { value = module.edge.cloudfront_domain_name }
output "route53_name_servers" { value = module.edge.name_servers }
