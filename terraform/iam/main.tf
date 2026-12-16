terraform {
  required_version = ">= 1.9, < 2"
  required_providers { aws = { source = "hashicorp/aws", version = "= 6.75.0" } }
}
provider "aws" {
  region              = "us-east-2"
  allowed_account_ids = [var.account_id]
  default_tags { tags = { Project = "eks-gitops", Environment = "sandbox", Owner = "CloudEngineering" } }
}

locals {
  account     = var.account_id
  name        = "orders-platform"
  eks         = "arn:aws:eks:us-east-2:${var.account_id}"
  operator    = var.operator_role_arn
  services    = { cluster = "eks.amazonaws.com", node = "ec2.amazonaws.com", cni = "pods.eks.amazonaws.com" }
  attachments = { cluster = ["cluster", "AmazonEKSClusterPolicy"], worker = ["node", "AmazonEKSWorkerNodePolicy"], images = ["node", "AmazonEC2ContainerRegistryPullOnly"], cni = ["cni", "AmazonEKS_CNI_Policy"] }
}
resource "aws_iam_role" "service" {
  for_each           = local.services
  name               = "OrdersEks-${each.key}"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [merge({ Effect = "Allow", Principal = { Service = each.value }, Action = each.key == "cni" ? ["sts:AssumeRole", "sts:TagSession"] : ["sts:AssumeRole"] }, each.key == "cni" ? { Condition = { StringEquals = { "aws:RequestTag/eks-cluster-name" = local.name, "aws:RequestTag/kubernetes-namespace" = "kube-system", "aws:RequestTag/kubernetes-service-account" = "aws-node" } } } : {})] })
}
resource "aws_iam_role_policy_attachment" "service" {
  for_each   = local.attachments
  role       = aws_iam_role.service[each.value[0]].name
  policy_arn = "arn:aws:iam::aws:policy/${each.value[1]}"
}
resource "aws_iam_role" "deploy" {
  name               = "OrdersEksProvisioner"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { AWS = local.operator }, Action = "sts:AssumeRole" }] })
}
resource "aws_iam_role_policy" "deploy" {
  role = aws_iam_role.deploy.id
  name = "OrdersEksLifecycle"
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["eks:*"], Resource = [for kind in ["cluster", "nodegroup", "addon", "access-entry", "podidentityassociation"] : "${local.eks}:${kind}/${local.name}${kind == "cluster" ? "" : "/*"}"] },
    { Effect = "Allow", Action = ["eks:ListClusters", "eks:DescribeAddonVersions", "eks:DescribeClusterVersions", "eks:ListAccessPolicies", "ec2:Describe*", "autoscaling:DescribeAutoScalingGroups"], Resource = "*", Condition = { StringEquals = { "aws:RequestedRegion" = "us-east-2" } } },
    { Effect = "Allow", Action = "ec2:RunInstances", Resource = "arn:aws:ec2:us-east-2:${var.account_id}:instance/*", Condition = { StringEquals = { "ec2:InstanceType" = ["t3.medium", "t3a.medium"] } } },
    { Effect = "Allow", Action = "ec2:RunInstances", Resource = ["arn:aws:ec2:us-east-2::image/*", "arn:aws:ec2:us-east-2::snapshot/*", "arn:aws:ec2:us-east-2:${var.account_id}:launch-template/*", "arn:aws:ec2:us-east-2:${var.account_id}:volume/*", "arn:aws:ec2:us-east-2:${var.account_id}:network-interface/*", "arn:aws:ec2:us-east-2:${var.account_id}:security-group/*", "arn:aws:ec2:us-east-2:${var.account_id}:subnet/${var.private_subnet_ids[0]}", "arn:aws:ec2:us-east-2:${var.account_id}:subnet/${var.private_subnet_ids[1]}"] },
    { Effect = "Allow", Action = "ec2:CreateTags", Resource = ["arn:aws:ec2:us-east-2:${var.account_id}:instance/*", "arn:aws:ec2:us-east-2:${var.account_id}:volume/*", "arn:aws:ec2:us-east-2:${var.account_id}:network-interface/*"], Condition = { StringEquals = { "ec2:CreateAction" = "RunInstances" } } },
    { Effect = "Allow", Action = "iam:PassRole", Resource = [for r in aws_iam_role.service : r.arn] },
    { Effect = "Allow", Action = ["iam:GetRole", "iam:ListAttachedRolePolicies"], Resource = [for r in aws_iam_role.service : r.arn] },
    { Effect = "Allow", Action = "iam:GetRole", Resource = "arn:aws:iam::${var.account_id}:role/aws-service-role/eks-nodegroup.amazonaws.com/AWSServiceRoleForAmazonEKSNodegroup" },
    { Effect = "Allow", Action = "iam:CreateServiceLinkedRole", Resource = "arn:aws:iam::${var.account_id}:role/aws-service-role/*", Condition = { StringEquals = { "iam:AWSServiceName" = ["eks.amazonaws.com", "eks-nodegroup.amazonaws.com", "spot.amazonaws.com", "autoscaling.amazonaws.com"] } } },
    { Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:DeleteLogGroup", "logs:PutRetentionPolicy", "logs:TagResource", "logs:UntagResource", "logs:ListTagsForResource"], Resource = "arn:aws:logs:us-east-2:${var.account_id}:log-group:/aws/eks/orders-platform/cluster*" },
    { Effect = "Allow", Action = "logs:DescribeLogGroups", Resource = "*", Condition = { StringEquals = { "aws:RequestedRegion" = "us-east-2" } } },
    { Effect = "Allow", Action = "ec2:CreateLaunchTemplate", Resource = "arn:aws:ec2:us-east-2:${var.account_id}:launch-template/*", Condition = { StringEquals = { "aws:RequestTag/Project" = "eks-gitops" } } },
    { Effect = "Allow", Action = "ec2:CreateTags", Resource = "arn:aws:ec2:us-east-2:${var.account_id}:launch-template/*", Condition = { StringEquals = { "ec2:CreateAction" = "CreateLaunchTemplate" } } },
    { Effect = "Allow", Action = ["ec2:DeleteLaunchTemplate", "ec2:CreateLaunchTemplateVersion", "ec2:ModifyLaunchTemplate"], Resource = "arn:aws:ec2:us-east-2:${var.account_id}:launch-template/*", Condition = { StringEquals = { "ec2:ResourceTag/Project" = "eks-gitops" } } }
  ] })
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
