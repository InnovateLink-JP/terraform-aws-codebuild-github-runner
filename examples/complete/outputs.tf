output "project_names" {
  description = "CodeBuild project names of the runners."
  value = {
    docker   = module.docker.project_name
    standard = module.standard.project_name
  }
}

output "runs_on_labels" {
  description = "First runs-on label of each runner."
  value = {
    docker   = module.docker.runs_on_label
    standard = module.standard.runs_on_label
  }
}

output "dockerhub_ecr_prefix" {
  description = "Image reference prefix that replaces docker.io in the jobs on the docker runner."
  value       = module.dockerhub_cache.registry_prefix
}
