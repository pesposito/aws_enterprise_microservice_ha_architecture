variable "name_prefix" {
  type = string
}

variable "cluster_name" {
  type = string
}

variable "oidc_provider_arn" {
  type = string
}

variable "oidc_provider_url" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "alertmanager_pagerduty_key_secret_arn" {
  type        = string
  description = "Secrets Manager ARN for PagerDuty integration key"
  default     = ""
}

variable "tags" {
  type    = map(string)
  default = {}
}
