variable "corp_cidrs" {
  type    = list(string)
  default = []
}

variable "cluster_admin_role_arns" {
  type    = list(string)
  default = []
}
