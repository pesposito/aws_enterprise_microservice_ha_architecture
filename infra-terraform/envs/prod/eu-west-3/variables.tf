variable "corp_cidrs" {
  type        = list(string)
  description = "Corporate/VPN CIDRs allowed to hit EKS public API endpoint"
  default     = []
}

variable "cluster_admin_role_arns" {
  type        = list(string)
  description = "IAM role ARNs (from IAM Identity Center) granted cluster-admin"
  default     = []
}

variable "argocd_admin_password_bcrypt" {
  type        = string
  sensitive   = true
  default     = ""
  description = "Initial ArgoCD admin password bcrypt hash. Rotate via SSO post-bootstrap."
}

variable "public_alb_dns_name" {
  type        = string
  description = "DNS name of the public ALB (created by AWS LB Controller from Ingress)"
  default     = "placeholder.elb.amazonaws.com"
}
