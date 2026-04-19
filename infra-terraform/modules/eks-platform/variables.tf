variable "cluster_name" {
  type = string
}

variable "cluster_endpoint" {
  type = string
}

variable "cluster_certificate_authority" {
  type = string
}

variable "oidc_provider_arn" {
  type = string
}

variable "oidc_provider_url" {
  type = string
}

variable "node_iam_role_name" {
  type = string
}

variable "node_iam_role_arn" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "region" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "argocd_admin_password_bcrypt" {
  type        = string
  description = "Bcrypt hash of ArgoCD admin password (only for initial bootstrap; SSO should be configured post-apply)"
  sensitive   = true
  default     = ""
}

variable "argocd_host" {
  type        = string
  description = "FQDN for ArgoCD ingress (e.g. argocd.mshop.example.com)"
}
