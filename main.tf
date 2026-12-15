data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

data "github_repository" "this" {
  name = var.github_repository

  lifecycle {
    postcondition {
      condition     = self.visibility != "public"
      error_message = "github_repository must not be public. Jobs triggered by pull requests from forks would run in this AWS account."
    }
  }
}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  partition   = data.aws_partition.current.partition
  region      = data.aws_region.current.region
  project_arn = "arn:${local.partition}:codebuild:${local.region}:${local.account_id}:project/${var.name}"

  ecr_statements = [for statement in [
    {
      Sid      = "AuthenticateToEcr"
      Effect   = "Allow"
      Action   = ["ecr:GetAuthorizationToken"]
      Resource = "*"
    },
    {
      Sid    = "PullThroughCache"
      Effect = "Allow"
      Action = [
        "ecr:BatchCheckLayerAvailability",
        "ecr:BatchGetImage",
        "ecr:BatchImportUpstreamImage",
        "ecr:GetDownloadUrlForLayer",
      ]
      Resource = var.pull_through_cache_repository_arns
    },
  ] : statement if length(var.pull_through_cache_repository_arns) > 0]
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/codebuild/${var.name}"
  retention_in_days = var.cloudwatch_log_retention_days
  tags              = var.tags
}

resource "aws_iam_role" "this" {
  name        = "${var.name}-role"
  description = "Service role of the ${var.name} CodeBuild GitHub Actions runner."
  tags        = var.tags

  # aws:SourceArn is the ARN of this project, built from var.name.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "CodeBuildAssumeRole"
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "codebuild.amazonaws.com" }
      Condition = {
        StringEquals = {
          "aws:SourceAccount" = local.account_id
          "aws:SourceArn"     = local.project_arn
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "this" {
  name = "${var.name}-policy"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid      = "WriteOwnLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.this.arn}:*"
      },
      {
        Sid      = "UseGitHubConnection"
        Effect   = "Allow"
        Action   = ["codeconnections:GetConnection", "codeconnections:GetConnectionToken"]
        Resource = var.github_connection_arn
      },
    ], local.ecr_statements)
  })
}

resource "aws_codebuild_project" "this" {
  name           = var.name
  description    = "Ephemeral GitHub Actions runner for ${data.github_repository.this.full_name}."
  service_role   = aws_iam_role.this.arn
  build_timeout  = var.build_timeout_minutes
  queued_timeout = var.queued_timeout_minutes
  tags           = var.tags

  concurrent_build_limit = var.concurrent_build_limit

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    compute_type                = var.compute_type
    image                       = var.image
    type                        = "LINUX_CONTAINER"
    image_pull_credentials_type = "CODEBUILD"
    privileged_mode             = var.privileged_mode

    dynamic "environment_variable" {
      for_each = var.environment_variables

      content {
        name  = environment_variable.key
        value = environment_variable.value
        type  = "PLAINTEXT"
      }
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name  = aws_cloudwatch_log_group.this.name
      stream_name = "runner"
      status      = "ENABLED"
    }

    s3_logs {
      status = "DISABLED"
    }
  }

  source {
    type                = "GITHUB"
    location            = data.github_repository.this.http_clone_url
    git_clone_depth     = 1
    report_build_status = false

    auth {
      type     = "CODECONNECTIONS"
      resource = var.github_connection_arn
    }
  }

  lifecycle {
    precondition {
      condition = (
        split(":", var.github_connection_arn)[3] == local.region
        && split(":", var.github_connection_arn)[4] == local.account_id
      )
      error_message = "github_connection_arn must belong to the current AWS account and region."
    }

    precondition {
      condition = alltrue([
        for arn in var.pull_through_cache_repository_arns :
        split(":", arn)[3] == local.region && split(":", arn)[4] == local.account_id
      ])
      error_message = "pull_through_cache_repository_arns must belong to the current AWS account and region."
    }
  }

  depends_on = [aws_iam_role_policy.this]
}

resource "aws_codebuild_webhook" "this" {
  project_name    = aws_codebuild_project.this.name
  build_type      = "BUILD"
  manual_creation = true

  dynamic "filter_group" {
    for_each = toset(var.workflow_name_patterns)

    content {
      filter {
        type    = "EVENT"
        pattern = "WORKFLOW_JOB_QUEUED"
      }

      filter {
        type    = "WORKFLOW_NAME"
        pattern = filter_group.value
      }
    }
  }
}

resource "github_repository_webhook" "this" {
  repository = var.github_repository
  events     = ["workflow_job"]

  configuration {
    url          = aws_codebuild_webhook.this.payload_url
    content_type = "json"
    insecure_ssl = false
    secret       = aws_codebuild_webhook.this.secret
  }
}

resource "github_actions_variable" "project_name" {
  count = var.github_actions_variable_name == null ? 0 : 1

  repository    = var.github_repository
  variable_name = var.github_actions_variable_name
  value         = aws_codebuild_project.this.name
}
