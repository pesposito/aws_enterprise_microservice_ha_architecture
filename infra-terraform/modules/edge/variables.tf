variable "name_prefix" {
  type = string
}

variable "domain_name" {
  type        = string
  description = "Apex domain (e.g. mshop.example.com)"
}

variable "subject_alternative_names" {
  type    = list(string)
  default = []
}

variable "origin_alb_dns_name" {
  type = string
}

variable "waf_rate_limit" {
  type    = number
  default = 2000
}

variable "geo_blocked_countries" {
  type    = list(string)
  default = []
}

variable "tags" {
  type    = map(string)
  default = {}
}
