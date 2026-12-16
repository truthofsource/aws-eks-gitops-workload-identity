terraform {
  required_version = ">= 1.9, < 2"
  required_providers {
    aws = { source = "hashicorp/aws", version = "= 6.75.0" }
  }
}

provider "aws" {
  region              = "us-east-2"
  allowed_account_ids = [var.account_id]
  default_tags { tags = { Project = "eks-gitops", Environment = "sandbox" } }
}

resource "aws_s3_bucket" "fixture" {
  bucket = "orders-eks-identity-${var.account_id}-us-east-2"
}

resource "aws_s3_bucket_public_access_block" "fixture" {
  bucket                  = aws_s3_bucket.fixture.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_object" "sample" {
  bucket  = aws_s3_bucket.fixture.id
  key     = "pilot/approved.txt"
  content = "orders-eks synthetic identity check"
}

resource "aws_iam_role" "reader" {
  name = "OrdersEks-workload-reader"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = { StringEquals = {
        "aws:RequestTag/eks-cluster-name"           = "orders-platform"
        "aws:RequestTag/kubernetes-namespace"       = "orders"
        "aws:RequestTag/kubernetes-service-account" = "orders-reader"
      } }
    }]
  })
}

resource "aws_iam_role_policy" "read_object" {
  role = aws_iam_role.reader.id
  name = "ReadApprovedObject"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = "${aws_s3_bucket.fixture.arn}/${aws_s3_object.sample.key}"
    }]
  })
}

resource "aws_eks_pod_identity_association" "reader" {
  cluster_name    = "orders-platform"
  namespace       = "orders"
  service_account = "orders-reader"
  role_arn        = aws_iam_role.reader.arn
}

variable "account_id" {
  description = "AWS account authorized for this lab."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Enter the 12-digit lab account ID."
  }
}
