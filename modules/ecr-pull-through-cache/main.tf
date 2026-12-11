data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  registry = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${data.aws_region.current.region}.${data.aws_partition.current.dns_suffix}"
}

resource "aws_ecr_pull_through_cache_rule" "this" {
  ecr_repository_prefix = var.repository_prefix
  upstream_registry_url = var.upstream_registry_url
  credential_arn        = var.credential_arn

  lifecycle {
    precondition {
      condition     = var.upstream_registry_url != "registry-1.docker.io" || var.credential_arn != null
      error_message = "credential_arn is required for Docker Hub."
    }

    precondition {
      condition = var.credential_arn == null || (
        split(":", var.credential_arn)[3] == data.aws_region.current.region
        && split(":", var.credential_arn)[4] == data.aws_caller_identity.current.account_id
      )
      error_message = "credential_arn must belong to the current AWS account and region."
    }
  }
}

resource "aws_ecr_repository" "this" {
  for_each = var.repositories

  name                 = "${var.repository_prefix}/${each.value}"
  force_delete         = true
  image_tag_mutability = "MUTABLE"
  tags                 = var.tags

  encryption_configuration {
    encryption_type = "AES256"
  }

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "this" {
  for_each = aws_ecr_repository.this

  repository = each.value.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Expire cached images after ${var.image_retention_days} days"
      selection = {
        tagStatus   = "any"
        countType   = "sinceImagePushed"
        countUnit   = "days"
        countNumber = var.image_retention_days
      }
      action = {
        type = "expire"
      }
    }]
  })
}
