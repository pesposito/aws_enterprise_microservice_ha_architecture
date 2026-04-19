variable "cluster_name" {
  type = string
}

variable "kubernetes_version" {
  type    = string
  default = "1.31"
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  type        = list(string)
  description = "Private subnet IDs for EKS control plane ENIs and node groups"
}

variable "public_subnet_ids" {
  type        = list(string)
  description = "Public subnets used for public-facing ALBs only"
  default     = []
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key for EKS secrets envelope encryption"
}

variable "endpoint_public_access" {
  type    = bool
  default = true
}

variable "endpoint_public_access_cidrs" {
  type        = list(string)
  description = "CIDRs allowed to reach the public API endpoint (corp/VPN)"
  default     = []
}

variable "cluster_log_types" {
  type    = list(string)
  default = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
}

variable "system_node_group" {
  type = object({
    instance_types = list(string)
    desired_size   = number
    min_size       = number
    max_size       = number
    disk_size_gb   = number
  })
  default = {
    instance_types = ["m6i.large"]
    desired_size   = 3
    min_size       = 3
    max_size       = 6
    disk_size_gb   = 50
  }
}

variable "cluster_admin_role_arns" {
  type        = list(string)
  description = "IAM role ARNs granted cluster-admin via EKS access entries"
  default     = []
}

variable "tags" {
  type    = map(string)
  default = {}
}
