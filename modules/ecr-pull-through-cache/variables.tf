variable "repository_prefix" {
  description = "ECR repository prefix of the pull-through cache rule and its repositories. Unique per AWS account and region."
  type        = string
  default     = "docker-hub"

  validation {
    condition = (
      length(var.repository_prefix) >= 2
      && length(var.repository_prefix) <= 30
      && can(regex("^(?:[a-z0-9]+(?:[._-][a-z0-9]+)*/)*[a-z0-9]+(?:[._-][a-z0-9]+)*$", var.repository_prefix))
    )
    error_message = "repository_prefix must be 2-30 characters of lowercase path segments separated by slashes, using letters, digits, and single '.', '_', or '-' separators."
  }
}

variable "upstream_registry_url" {
  description = "Upstream registry of the pull-through cache rule."
  type        = string
  default     = "registry-1.docker.io"
}

variable "credential_arn" {
  description = "Secrets Manager ARN, in the same account and region, of a secret named ecr-pullthroughcache/* that holds the upstream username and accessToken. Null for upstream registries that need no credential."
  type        = string
  default     = null

  validation {
    condition = var.credential_arn == null || can(regex(
      "^arn:[^:]+:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:ecr-pullthroughcache/.+$",
      var.credential_arn,
    ))
    error_message = "credential_arn must be null or the ARN of a Secrets Manager secret named ecr-pullthroughcache/*."
  }
}

variable "repositories" {
  description = "Upstream repository paths to cache, such as library/node. Only these repositories are created."
  type        = set(string)

  validation {
    condition     = length(var.repositories) > 0
    error_message = "repositories must contain at least one repository path."
  }

  validation {
    condition = alltrue([
      for repository in var.repositories :
      can(regex("^[a-z0-9]+(?:[._-][a-z0-9]+)*(?:/[a-z0-9]+(?:[._-][a-z0-9]+)*)*$", repository))
    ])
    error_message = "repositories must contain lowercase repository paths such as library/node."
  }
}

variable "image_retention_days" {
  description = "Days to keep a cached image after it was pulled into ECR. A later pull imports an expired image again."
  type        = number
  default     = 30

  validation {
    condition     = var.image_retention_days >= 1 && var.image_retention_days <= 365
    error_message = "image_retention_days must be between 1 and 365."
  }
}

variable "tags" {
  description = "Tags applied to the cache repositories."
  type        = map(string)
  default     = {}
  nullable    = false
}
