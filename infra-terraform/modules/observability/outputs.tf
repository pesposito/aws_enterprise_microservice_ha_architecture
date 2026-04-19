output "prometheus_workspace_id" { value = aws_prometheus_workspace.this.id }
output "prometheus_endpoint" { value = aws_prometheus_workspace.this.prometheus_endpoint }
output "grafana_workspace_id" { value = aws_grafana_workspace.this.id }
output "grafana_endpoint" { value = aws_grafana_workspace.this.endpoint }
output "prom_agent_role_arn" { value = aws_iam_role.prom_agent.arn }
output "fluentbit_role_arn" { value = aws_iam_role.fluentbit.arn }
output "apps_log_group_name" { value = aws_cloudwatch_log_group.apps.name }
output "alerts_sns_topic_arn" { value = aws_sns_topic.alerts.arn }
