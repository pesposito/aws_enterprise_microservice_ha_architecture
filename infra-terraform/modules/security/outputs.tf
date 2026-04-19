output "kms_key_arns" {
  value = { for k, v in aws_kms_key.domain : k => v.arn }
}

output "kms_key_ids" {
  value = { for k, v in aws_kms_key.domain : k => v.key_id }
}

output "guardduty_detector_id" {
  value = var.enable_guardduty ? aws_guardduty_detector.this[0].id : null
}
