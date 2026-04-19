output "karpenter_controller_role_arn" { value = aws_iam_role.karpenter_controller.arn }
output "aws_lb_controller_role_arn" { value = aws_iam_role.aws_lb_controller.arn }
output "external_secrets_role_arn" { value = aws_iam_role.external_secrets.arn }
output "external_dns_role_arn" { value = aws_iam_role.external_dns.arn }
