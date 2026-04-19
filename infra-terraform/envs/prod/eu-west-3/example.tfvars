corp_cidrs = [
  "203.0.113.0/24",  # Paris office
  "198.51.100.0/24", # Lyon office
]

cluster_admin_role_arns = [
  "arn:aws:iam::123456789012:role/AWSReservedSSO_PlatformAdmin_abcdef",
]

# Generated via: htpasswd -bnBC 10 "" 'your-password' | tr -d ':\n'
argocd_admin_password_bcrypt = "$2a$10$REPLACE_WITH_BCRYPT_HASH"

# Optional — populated after first apply (post-Ingress creation)
public_alb_dns_name = "k8s-default-xxxx.eu-west-3.elb.amazonaws.com"
