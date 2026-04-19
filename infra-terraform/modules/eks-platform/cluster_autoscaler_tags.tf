# Tag node SG and subnets for Karpenter auto-discovery
resource "aws_ec2_tag" "node_sg_discovery" {
  resource_id = data.aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  key         = "karpenter.sh/discovery"
  value       = var.cluster_name
}

data "aws_eks_cluster" "this" {
  name = var.cluster_name
}
