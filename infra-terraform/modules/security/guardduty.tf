resource "aws_guardduty_detector" "this" {
  count                        = var.enable_guardduty ? 1 : 0
  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES"
  tags                         = var.tags
}

locals {
  guardduty_features = var.enable_guardduty ? {
    s3-logs          = { additional = [] }
    eks-audit        = { additional = [] }
    ebs-malware      = { additional = [] }
    rds-login-events = { additional = [] }
    eks-runtime      = { additional = ["EKS_ADDON_MANAGEMENT"] }
    lambda-network   = { additional = [] }
  } : {}

  feature_name_map = {
    s3-logs          = "S3_DATA_EVENTS"
    eks-audit        = "EKS_AUDIT_LOGS"
    ebs-malware      = "EBS_MALWARE_PROTECTION"
    rds-login-events = "RDS_LOGIN_EVENTS"
    eks-runtime      = "RUNTIME_MONITORING"
    lambda-network   = "LAMBDA_NETWORK_LOGS"
  }
}

resource "aws_guardduty_detector_feature" "this" {
  for_each    = local.guardduty_features
  detector_id = aws_guardduty_detector.this[0].id
  name        = local.feature_name_map[each.key]
  status      = "ENABLED"

  dynamic "additional_configuration" {
    for_each = each.value.additional
    content {
      name   = additional_configuration.value
      status = "ENABLED"
    }
  }
}
