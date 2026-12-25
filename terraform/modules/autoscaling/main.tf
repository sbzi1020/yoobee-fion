variable "project" { type = string }
variable "cluster_name" { type = string }
variable "service_names" { type = map(string) }
variable "sns_topic_arn" { type = string }

resource "aws_appautoscaling_target" "this" {
  for_each           = var.service_names
  service_namespace  = "ecs"
  scalable_dimension = "ecs:service:DesiredCount"
  resource_id        = "service/${var.cluster_name}/${each.value}"
  min_capacity       = 2
  max_capacity       = 4
}

resource "aws_appautoscaling_policy" "out" {
  for_each           = aws_appautoscaling_target.this
  name               = "${var.project}-${each.key}-scale-out"
  service_namespace  = each.value.service_namespace
  scalable_dimension = each.value.scalable_dimension
  resource_id        = each.value.resource_id
  policy_type        = "StepScaling"
  step_scaling_policy_configuration {
    adjustment_type         = "ChangeInCapacity"
    cooldown                = 60
    metric_aggregation_type = "Average"
    step_adjustment {
      metric_interval_lower_bound = 0
      scaling_adjustment          = 1
    }
  }
}

resource "aws_appautoscaling_policy" "in" {
  for_each           = aws_appautoscaling_target.this
  name               = "${var.project}-${each.key}-scale-in"
  service_namespace  = each.value.service_namespace
  scalable_dimension = each.value.scalable_dimension
  resource_id        = each.value.resource_id
  policy_type        = "StepScaling"
  step_scaling_policy_configuration {
    adjustment_type         = "ChangeInCapacity"
    cooldown                = 300
    metric_aggregation_type = "Average"
    step_adjustment {
      metric_interval_upper_bound = 0
      scaling_adjustment          = -1
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "high" {
  for_each            = var.service_names
  alarm_name          = "${var.project}-${each.key}-high-cpu"
  namespace           = "AWS/ECS"
  metric_name         = "CPUUtilization"
  dimensions          = { ClusterName = var.cluster_name, ServiceName = each.value }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 2
  threshold           = 70
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [aws_appautoscaling_policy.out[each.key].arn, var.sns_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "low" {
  for_each            = var.service_names
  alarm_name          = "${var.project}-${each.key}-low-cpu"
  namespace           = "AWS/ECS"
  metric_name         = "CPUUtilization"
  dimensions          = { ClusterName = var.cluster_name, ServiceName = each.value }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 5
  threshold           = 20
  comparison_operator = "LessThanThreshold"
  alarm_actions       = [aws_appautoscaling_policy.in[each.key].arn, var.sns_topic_arn]
}
