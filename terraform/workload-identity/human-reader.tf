resource "aws_iam_role" "human_reader" {
  name = "OrdersEks-human-reader"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        AWS = var.operator_role_arn
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_eks_access_entry" "human_reader" {
  cluster_name  = "orders-platform"
  principal_arn = aws_iam_role.human_reader.arn
}

resource "aws_eks_access_policy_association" "human_reader" {
  cluster_name  = aws_eks_access_entry.human_reader.cluster_name
  principal_arn = aws_eks_access_entry.human_reader.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
  access_scope {
    type       = "namespace"
    namespaces = ["orders"]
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
