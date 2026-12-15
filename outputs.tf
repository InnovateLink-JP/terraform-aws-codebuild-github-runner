output "project_name" {
  description = "Name of the CodeBuild project."
  value       = aws_codebuild_project.this.name
}

output "project_arn" {
  description = "ARN of the CodeBuild project."
  value       = aws_codebuild_project.this.arn
}

output "role_name" {
  description = "Name of the CodeBuild service role. Attach additional policies to it when jobs need AWS access."
  value       = aws_iam_role.this.name
}

output "role_arn" {
  description = "ARN of the CodeBuild service role."
  value       = aws_iam_role.this.arn
}

output "log_group_name" {
  description = "CloudWatch Logs group of the runner bootstrap and lifecycle logs."
  value       = aws_cloudwatch_log_group.this.name
}

output "github_repository_webhook_id" {
  description = "ID of the GitHub repository webhook that forwards workflow_job events to CodeBuild."
  value       = github_repository_webhook.this.id
}

output "runs_on_label" {
  description = "First label for runs-on in workflow jobs that run on this runner."
  value       = "codebuild-${aws_codebuild_project.this.name}-$${{ github.run_id }}-$${{ github.run_attempt }}"
}
