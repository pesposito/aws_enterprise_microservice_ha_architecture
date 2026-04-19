variable "name_prefix" {
  type = string
}

variable "enable_guardduty" {
  type    = bool
  default = true
}

variable "enable_security_hub" {
  type    = bool
  default = true
}

variable "enable_config" {
  type    = bool
  default = true
}

variable "kms_deletion_window" {
  type    = number
  default = 30
}

variable "tags" {
  type    = map(string)
  default = {}
}
