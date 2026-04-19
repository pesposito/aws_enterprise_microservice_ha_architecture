output "cluster_endpoint" { value = aws_rds_cluster.this.endpoint }
output "cluster_reader_endpoint" { value = aws_rds_cluster.this.reader_endpoint }
output "cluster_id" { value = aws_rds_cluster.this.id }
output "proxy_endpoint" { value = aws_db_proxy.this.endpoint }
output "master_secret_arn" { value = aws_secretsmanager_secret.master.arn }
output "security_group_id" { value = aws_security_group.this.id }
