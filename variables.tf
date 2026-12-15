variable "name" {
  description = "Name of the CodeBuild project. Also used for the IAM role, the inline policy, and the log group. Must be unique in the AWS account and region."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,58}$", var.name))
    error_message = "name must be 2-59 lowercase letters, digits, or hyphens and start with a letter or digit."
  }
}

variable "github_repository" {
  description = "GitHub repository name without the owner. The owner is the owner of the configured github provider."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]{1,100}$", var.github_repository))
    error_message = "github_repository must be a valid GitHub repository name without an owner."
  }
}

variable "github_connection_arn" {
  description = "ARN of an AVAILABLE AWS CodeConnections GitHub connection in the same account and region."
  type        = string

  validation {
    condition     = can(regex("^arn:[^:]+:codeconnections:[a-z0-9-]+:[0-9]{12}:connection/[0-9a-f-]+$", var.github_connection_arn))
    error_message = "github_connection_arn must be a CodeConnections connection ARN."
  }
}

variable "workflow_name_patterns" {
  description = "Regular expressions for the workflow names (the run-name when the workflow defines one) whose queued jobs start a build. Each pattern must be anchored with ^ and $; a pattern containing | must anchor every alternative."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.workflow_name_patterns) > 0
    error_message = "workflow_name_patterns must contain at least one pattern."
  }

  validation {
    condition = alltrue([
      for pattern in var.workflow_name_patterns :
      length(pattern) > 2 && length(pattern) <= 255 && startswith(pattern, "^") && endswith(pattern, "$")
    ])
    error_message = "workflow_name_patterns must contain regular expressions of at most 255 characters anchored with ^ and $."
  }
}

variable "compute_type" {
  description = "CodeBuild compute type."
  type        = string
  default     = "BUILD_GENERAL1_SMALL"

  validation {
    condition     = contains(["BUILD_GENERAL1_SMALL", "BUILD_GENERAL1_MEDIUM", "BUILD_GENERAL1_LARGE"], var.compute_type)
    error_message = "compute_type must be BUILD_GENERAL1_SMALL, BUILD_GENERAL1_MEDIUM, or BUILD_GENERAL1_LARGE."
  }
}

variable "privileged_mode" {
  description = "Run the build container in privileged mode. Required for jobs that run Docker."
  type        = bool
  default     = false
}

variable "image" {
  description = "AWS-managed CodeBuild image for the runner."
  type        = string
  default     = "aws/codebuild/standard:8.0"

  validation {
    condition     = startswith(var.image, "aws/codebuild/")
    error_message = "image must be an AWS-managed CodeBuild image such as aws/codebuild/standard:8.0."
  }
}

variable "environment_variables" {
  description = "Plaintext environment variables available to every job on this runner. Do not put secrets here."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition = alltrue([
      for name in keys(var.environment_variables) :
      can(regex("^[A-Za-z_][A-Za-z0-9_]*$", name)) && !startswith(upper(name), "CODEBUILD_")
    ])
    error_message = "environment_variables keys must be valid variable names and must not start with CODEBUILD_."
  }
}

variable "pull_through_cache_repository_arns" {
  description = "ECR repository ARNs that this runner may pull from, including importing missing images from the upstream registry through a pull-through cache rule."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for arn in var.pull_through_cache_repository_arns :
      can(regex("^arn:[^:]+:ecr:[a-z0-9-]+:[0-9]{12}:repository/[a-z0-9][a-z0-9._/-]*$", arn))
    ])
    error_message = "pull_through_cache_repository_arns must contain ECR repository ARNs without wildcards."
  }
}

variable "github_actions_variable_name" {
  description = "Name of a GitHub Actions repository variable to set to the CodeBuild project name. Null creates no variable."
  type        = string
  default     = null

  validation {
    condition = var.github_actions_variable_name == null || (
      can(regex("^[A-Za-z_][A-Za-z0-9_]*$", var.github_actions_variable_name))
      && !startswith(upper(coalesce(var.github_actions_variable_name, "-")), "GITHUB_")
    )
    error_message = "github_actions_variable_name must be null or a valid variable name that does not start with GITHUB_."
  }
}

variable "build_timeout_minutes" {
  description = "Maximum duration of one build, which runs one GitHub Actions job."
  type        = number
  default     = 60

  validation {
    condition     = var.build_timeout_minutes >= 5 && var.build_timeout_minutes <= 2160
    error_message = "build_timeout_minutes must be between 5 and 2160."
  }
}

variable "queued_timeout_minutes" {
  description = "Maximum time a build can remain queued."
  type        = number
  default     = 60

  validation {
    condition     = var.queued_timeout_minutes >= 5 && var.queued_timeout_minutes <= 480
    error_message = "queued_timeout_minutes must be between 5 and 480."
  }
}

variable "concurrent_build_limit" {
  description = "Maximum number of builds of this project that run at the same time, which is the number of jobs. When the limit is reached, new builds are not started (not queued). Null leaves only the account quota, which queues builds up to queued_timeout_minutes."
  type        = number
  default     = null

  validation {
    condition     = var.concurrent_build_limit == null || coalesce(var.concurrent_build_limit, 1) >= 1
    error_message = "concurrent_build_limit must be null or at least 1."
  }
}

variable "cloudwatch_log_retention_days" {
  description = "Retention period of the runner bootstrap and lifecycle logs. Job output stays in the GitHub job log."
  type        = number
  default     = 14

  validation {
    condition = contains([
      1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365,
      400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653,
    ], var.cloudwatch_log_retention_days)
    error_message = "cloudwatch_log_retention_days must be a retention value supported by CloudWatch Logs."
  }
}

variable "tags" {
  description = "Tags applied to all taggable AWS resources."
  type        = map(string)
  default     = {}
  nullable    = false
}
