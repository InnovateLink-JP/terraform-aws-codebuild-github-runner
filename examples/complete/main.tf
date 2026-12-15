module "dockerhub_cache" {
  source = "../../modules/ecr-pull-through-cache"

  repository_prefix = "${var.name_prefix}-docker-hub"
  credential_arn    = var.dockerhub_credential_arn
  repositories      = var.dockerhub_repositories
}

module "docker" {
  source = "../.."

  name                   = "${var.name_prefix}-docker"
  github_repository      = var.github_repository
  github_connection_arn  = var.github_connection_arn
  workflow_name_patterns = var.workflow_name_patterns

  compute_type           = "BUILD_GENERAL1_MEDIUM"
  privileged_mode        = true
  concurrent_build_limit = var.concurrent_build_limit

  pull_through_cache_repository_arns = module.dockerhub_cache.repository_arns
  environment_variables = {
    DOCKERHUB_ECR_PREFIX = module.dockerhub_cache.registry_prefix
  }

  github_actions_variable_name = "CODEBUILD_DOCKER_PROJECT_NAME"
}

module "standard" {
  source = "../.."

  name                   = "${var.name_prefix}-standard"
  github_repository      = var.github_repository
  github_connection_arn  = var.github_connection_arn
  workflow_name_patterns = var.workflow_name_patterns

  concurrent_build_limit       = var.concurrent_build_limit
  github_actions_variable_name = "CODEBUILD_STANDARD_PROJECT_NAME"
}
