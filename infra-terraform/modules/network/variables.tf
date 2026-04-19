variable "name_prefix" {
  type        = string
  description = "Prefix for resources (e.g. mshop-prod-euw3)"
}

variable "vpc_cidr" {
  type        = string
  description = "VPC CIDR block"
}

variable "azs" {
  type        = list(string)
  description = "Availability zones (3 required for HA)"
  validation {
    condition     = length(var.azs) == 3
    error_message = "Exactly 3 AZs required for HA design."
  }
}

variable "public_subnet_cidrs" {
  type = list(string)
}

variable "private_app_subnet_cidrs" {
  type = list(string)
}

variable "private_data_subnet_cidrs" {
  type = list(string)
}

variable "enable_flow_logs" {
  type    = bool
  default = true
}

variable "flow_logs_retention_days" {
  type    = number
  default = 90
}

variable "tags" {
  type    = map(string)
  default = {}
}
