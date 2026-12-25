module "network" {
  source         = "./modules/network"
  project        = var.project
  vpc_cidr       = var.vpc_cidr
  public_subnets = var.public_subnets
}

module "security" {
  source         = "./modules/security"
  project        = var.project
  vpc_id         = module.network.vpc_id
  vpc_cidr       = var.vpc_cidr
  container_port = var.container_port
}

module "ecr" {
  source   = "./modules/ecr"
  project  = var.project
  services = keys(var.services)
}

module "data" {
  source  = "./modules/data"
  project = var.project
}

module "alb" {
  source         = "./modules/alb"
  project        = var.project
  services       = keys(var.services)
  vpc_id         = module.network.vpc_id
  subnet_ids     = module.network.public_subnet_ids
  alb_sg_id      = module.security.alb_sg_id
  container_port = var.container_port
}

module "ecs" {
  source             = "./modules/ecs"
  project            = var.project
  region             = var.region
  services           = var.services
  container_port     = var.container_port
  subnet_ids         = module.network.public_subnet_ids
  ecs_sg_id          = module.security.ecs_sg_id
  repository_urls    = module.ecr.repository_urls
  target_group_arns  = module.alb.blue_target_group_arns
  table_name         = module.data.table_name
  table_arn          = module.data.table_arn
  assets_bucket_name = module.data.assets_bucket_name
  assets_bucket_arn  = module.data.assets_bucket_arn

  depends_on = [module.alb]
}

module "monitoring" {
  source           = "./modules/monitoring"
  project          = var.project
  region           = var.region
  alert_email      = var.alert_email
  cluster_name     = module.ecs.cluster_name
  service_names    = module.ecs.service_names
  alb_arn_suffixes = module.alb.alb_arn_suffixes
}

module "autoscaling" {
  source        = "./modules/autoscaling"
  project       = var.project
  cluster_name  = module.ecs.cluster_name
  service_names = module.ecs.service_names
  sns_topic_arn = module.monitoring.sns_topic_arn
}

module "cicd" {
  source                   = "./modules/cicd"
  project                  = var.project
  services                 = keys(var.services)
  github_repo              = var.github_repo
  github_branch            = var.github_branch
  artifact_bucket_name     = module.data.artifact_bucket_name
  artifact_bucket_arn      = module.data.artifact_bucket_arn
  repository_urls          = module.ecr.repository_urls
  repository_arns          = module.ecr.repository_arns
  cluster_name             = module.ecs.cluster_name
  service_names            = module.ecs.service_names
  task_families            = module.ecs.task_families
  task_role_arns           = module.ecs.task_role_arns
  listener_arns            = module.alb.https_listener_arns
  blue_target_group_names  = module.alb.blue_target_group_names
  green_target_group_names = module.alb.green_target_group_names
  sns_topic_arn            = module.monitoring.sns_topic_arn
}

module "identity" {
  source             = "./modules/identity"
  saml_metadata_file = var.saml_metadata_file
}
