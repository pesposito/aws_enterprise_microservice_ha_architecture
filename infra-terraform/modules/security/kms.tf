data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  kms_domains = toset(["eks", "rds", "s3", "secrets", "logs", "ebs"])
}

resource "aws_kms_key" "domain" {
  for_each                = local.kms_domains
  description             = "CMK for ${each.key} - ${var.name_prefix}"
  deletion_window_in_days = var.kms_deletion_window
  enable_key_rotation     = true
  multi_region            = contains(["secrets", "rds"], each.key)

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnableRoot"
        Effect    = "Allow"
        Principal = { AWS = "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AllowCloudWatchLogs"
        Effect    = "Allow"
        Principal = { Service = "logs.${data.aws_region.current.name}.amazonaws.com" }
        Action = [
          "kms:Encrypt*",
          "kms:Decrypt*",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:Describe*"
        ]
        Resource = "*"
        Condition = {
          ArnLike = {
            "kms:EncryptionContext:aws:logs:arn" = "arn:${data.aws_partition.current.partition}:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:*"
          }
        }
      }
    ]
  })

  tags = merge(var.tags, { Domain = each.key })
}

resource "aws_kms_alias" "domain" {
  for_each      = local.kms_domains
  name          = "alias/${var.name_prefix}-${each.key}"
  target_key_id = aws_kms_key.domain[each.key].key_id
}

data "aws_region" "current" {}
