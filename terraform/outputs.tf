output "vpc_id" {
  value = module.network.vpc_id
}
output "alb_urls" {
  value = { for k, v in module.alb.alb_dns_names : k => "https://${v}" }
}
output "repository_urls" {
  value = module.ecr.repository_urls
}
output "sns_topic_arn" {
  value = module.monitoring.sns_topic_arn
}
output "entra_app_role_values" {
  description = "Paste these into the Value field of the Entra app roles"
  value       = module.identity.app_role_values
}
