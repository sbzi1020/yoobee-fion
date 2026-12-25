variable "project" { type = string }
variable "region" { type = string }
variable "alert_email" { type = string }
variable "cluster_name" { type = string }
variable "service_names" { type = map(string) }
variable "alb_arn_suffixes" { type = map(string) }

data "aws_caller_identity" "current" {}

resource "aws_sns_topic" "alerts" {
  name = "${var.project}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_sns_topic_policy" "alerts" {
  arn = aws_sns_topic.alerts.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = ["events.amazonaws.com", "cloudwatch.amazonaws.com"] }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.alerts.arn
    }]
  })
}

resource "aws_cloudwatch_dashboard" "this" {
  dashboard_name = "${var.project}-dashboard"
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title   = "ECS CPU %", region = var.region, stat = "Average", period = 60
          metrics = [for s in values(var.service_names) : ["AWS/ECS", "CPUUtilization", "ClusterName", var.cluster_name, "ServiceName", s]]
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title   = "Running tasks", region = var.region, stat = "Average", period = 60
          metrics = [for s in values(var.service_names) : ["ECS/ContainerInsights", "RunningTaskCount", "ClusterName", var.cluster_name, "ServiceName", s]]
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 24, height = 6
        properties = {
          title   = "ALB requests", region = var.region, stat = "Sum", period = 60
          metrics = [for a in values(var.alb_arn_suffixes) : ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", a]]
        }
      }
    ]
  })
}

output "sns_topic_arn" { value = aws_sns_topic.alerts.arn }
