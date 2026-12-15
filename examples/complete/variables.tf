variable "aws_region" {
  description = "AWS region of the runners. Must match the region of github_connection_arn."
  type        = string
  default     = "ap-northeast-1"
}

variable "name_prefix" {
  description = "Prefix of the CodeBuild project names. Unique per AWS account and region."
  type        = string
}

variable "github_owner" {
  description = "GitHub user or organization that owns the repository."
  type        = string
}

variable "github_repository" {
  description = "GitHub repository name without the owner."
  type        = string
}

variable "github_connection_arn" {
  description = "ARN of the AVAILABLE CodeConnections GitHub connection."
  type        = string
}

variable "dockerhub_credential_arn" {
  description = "Secrets Manager ARN of the ecr-pullthroughcache/* secret that holds the Docker Hub username and accessToken."
  type        = string
}

variable "dockerhub_repositories" {
  description = "Docker Hub repositories pulled by the jobs on the docker runner."
  type        = set(string)
  default     = ["library/node"]
}

variable "concurrent_build_limit" {
  description = "Maximum number of concurrent builds of each runner. Null leaves only the account quota."
  type        = number
  default     = null
}

variable "workflow_name_patterns" {
  description = "Workflow names whose jobs run on the runners."
  type        = list(string)
  default     = ["^CI$"]
}
