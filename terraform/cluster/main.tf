terraform {
  required_version = ">= 1.9, < 2"
  required_providers { aws = { source = "hashicorp/aws", version = "= 6.75.0" } }
}
provider "aws" {
  region              = "us-east-2"
  allowed_account_ids = [var.account_id]
  default_tags { tags = { Project = "eks-gitops", Environment = "sandbox", Owner = "CloudEngineering" } }
}

variable "operator_ipv4_cidr" {
  type = string
  validation {
    condition     = can(cidrnetmask(var.operator_ipv4_cidr)) && endswith(var.operator_ipv4_cidr, "/32")
    error_message = "Supply the administration workstation's public IPv4 /32."
  }
}
locals {
  name     = "orders-platform"
  subnets  = var.private_subnet_ids
  iam      = "arn:aws:iam::${var.account_id}:role"
  operator = var.operator_role_arn
}
resource "aws_cloudwatch_log_group" "control" {
  name              = "/aws/eks/${local.name}/cluster"
  retention_in_days = 7
}
resource "aws_eks_cluster" "orders" {
  name                          = local.name
  version                       = "1.37"
  role_arn                      = "${local.iam}/OrdersEks-cluster"
  bootstrap_self_managed_addons = false
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }
  vpc_config {
    subnet_ids              = local.subnets
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = [var.operator_ipv4_cidr]
  }
  enabled_cluster_log_types = ["api", "audit", "authenticator"]
  depends_on                = [aws_cloudwatch_log_group.control]
}
resource "aws_eks_access_entry" "operator" {
  cluster_name  = aws_eks_cluster.orders.name
  principal_arn = local.operator
}
resource "aws_eks_access_entry" "bootstrap" {
  cluster_name  = aws_eks_cluster.orders.name
  principal_arn = "${local.iam}/OrdersEksProvisioner"
}
resource "aws_eks_access_policy_association" "bootstrap" {
  cluster_name  = aws_eks_cluster.orders.name
  principal_arn = aws_eks_access_entry.bootstrap.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope { type = "cluster" }
}
resource "aws_eks_access_policy_association" "view" {
  cluster_name  = aws_eks_cluster.orders.name
  principal_arn = aws_eks_access_entry.operator.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
  access_scope { type = "cluster" }
}
resource "aws_eks_access_policy_association" "edit" {
  cluster_name  = aws_eks_cluster.orders.name
  principal_arn = aws_eks_access_entry.operator.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
  access_scope {
    type       = "namespace"
    namespaces = ["default"]
  }
}
resource "aws_launch_template" "workers" {
  name_prefix = "orders-platform-"
  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      encrypted             = true
      volume_type           = "gp3"
      volume_size           = 20
      delete_on_termination = true
    }
  }
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
}
resource "aws_eks_addon" "network" {
  for_each      = { "vpc-cni" = "v1.22.4-eksbuild.14", "eks-pod-identity-agent" = "v1.4.1-eksbuild.3", "kube-proxy" = "v1.37.0-eksbuild.45" }
  cluster_name  = aws_eks_cluster.orders.name
  addon_name    = each.key
  addon_version = each.value
  dynamic "pod_identity_association" {
    for_each = each.key == "vpc-cni" ? [1] : []
    content {
      role_arn        = "${local.iam}/OrdersEks-cni"
      service_account = "aws-node"
    }
  }
}
resource "aws_eks_node_group" "workers" {
  cluster_name    = aws_eks_cluster.orders.name
  node_group_name = "private-workers"
  node_role_arn   = "${local.iam}/OrdersEks-node"
  subnet_ids      = local.subnets
  ami_type        = "AL2023_x86_64_STANDARD"
  capacity_type   = "SPOT"
  instance_types  = ["t3.medium", "t3a.medium"]
  scaling_config {
    desired_size = 2
    min_size     = 2
    max_size     = 2
  }
  launch_template {
    id      = aws_launch_template.workers.id
    version = aws_launch_template.workers.latest_version
  }
}
resource "aws_eks_addon" "dns" {
  cluster_name  = aws_eks_cluster.orders.name
  addon_name    = "coredns"
  addon_version = "v1.14.7-eksbuild.35"
  depends_on    = [aws_eks_node_group.workers, aws_eks_addon.network]
}

variable "account_id" {
  description = "AWS account authorized for this lab."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Enter the 12-digit lab account ID."
  }
}

variable "private_subnet_ids" {
  description = "Two existing private subnets in different Availability Zones in us-east-2."
  type        = tuple([string, string])
  validation {
    condition     = length(distinct(var.private_subnet_ids)) == 2 && alltrue([for id in var.private_subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "Supply two distinct subnet IDs."
  }
}

variable "operator_role_arn" {
  description = "IAM role of the authorized lab operator in the selected AWS account."
  type        = string
  validation {
    condition     = startswith(var.operator_role_arn, "arn:aws:iam::${var.account_id}:role/") && !strcontains(var.operator_role_arn, "*")
    error_message = "Supply one role ARN from the authorized account."
  }
}
