output "registry_prefix" {
  description = "Image reference prefix that replaces the upstream registry, such as 123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/docker-hub."
  value       = "${local.registry}/${aws_ecr_pull_through_cache_rule.this.ecr_repository_prefix}"
}

output "repository_names" {
  description = "Names of the cache repositories."
  value       = sort([for repository in aws_ecr_repository.this : repository.name])
}

output "repository_arns" {
  description = "ARNs of the cache repositories. Pass them to the runner module's pull_through_cache_repository_arns."
  value       = sort([for repository in aws_ecr_repository.this : repository.arn])
}
