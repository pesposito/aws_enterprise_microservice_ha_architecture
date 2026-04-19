variable "name" {
  type        = string
  description = "Cluster name (e.g. mshop-prod-euw3-main)"
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  type        = list(string)
  description = "Private data subnet IDs"
}

variable "allowed_security_group_ids" {
  type        = list(string)
  description = "SG IDs allowed to connect (typically EKS node SG)"
}

variable "engine_version" {
  type    = string
  default = "16.4"
}

variable "instance_class" {
  type    = string
  default = "db.r6g.large"
}

variable "reader_count" {
  type    = number
  default = 2
}

variable "database_name" {
  type    = string
  default = "appdb"
}

variable "master_username" {
  type    = string
  default = "dbadmin"
}

variable "kms_key_arn" {
  type        = string
  description = "CMK for storage + Performance Insights"
}

variable "backup_retention_days" {
  type    = number
  default = 35
}

variable "preferred_backup_window" {
  type    = string
  default = "02:00-04:00"
}

variable "preferred_maintenance_window" {
  type    = string
  default = "sun:04:00-sun:06:00"
}

variable "deletion_protection" {
  type    = bool
  default = true
}

variable "enable_global_cluster" {
  type    = bool
  default = false
}

variable "tags" {
  type    = map(string)
  default = {}
}
