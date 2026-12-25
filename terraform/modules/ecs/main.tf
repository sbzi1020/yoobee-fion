variable "project" { type = string }
variable "region" { type = string }
variable "services" { type = map(object({ cpu = number, memory = number })) }
variable "container_port" { type = number }
variable "subnet_ids" { type = list(string) }
variable "ecs_sg_id" { type = string }
variable "repository_urls" { type = map(string) }
variable "target_group_arns" { type = map(string) }
variable "table_name" { type = string }
variable "table_arn" { type = string }
variable "assets_bucket_name" { type = string }
variable "assets_bucket_arn" { type = string }

resource "aws_ecs_cluster" "this" {
  name = "${var.project}-cluster"
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_cloudwatch_log_group" "this" {
  for_each          = var.services
  name              = "/ecs/${var.project}-${each.key}"
  retention_in_days = 14
}

data "aws_iam_policy_document" "assume_tasks" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# for ECS: pull image, write logs
resource "aws_iam_role" "execution" {
  name               = "${var.project}-ecs-execution"
  assume_role_policy = data.aws_iam_policy_document.assume_tasks.json
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# for the app code
resource "aws_iam_role" "task" {
  for_each           = var.services
  name               = "${var.project}-${each.key}-task"
  assume_role_policy = data.aws_iam_policy_document.assume_tasks.json
}

resource "aws_iam_role_policy" "backend" {
  name = "app-data-access"
  role = aws_iam_role.task["backend"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["dynamodb:PutItem", "dynamodb:Scan"], Resource = var.table_arn },
      { Effect = "Allow", Action = ["s3:GetObject"], Resource = "${var.assets_bucket_arn}/*" }
    ]
  })
}

resource "aws_ecs_task_definition" "this" {
  for_each                 = var.services
  family                   = "${var.project}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = each.value.cpu
  memory                   = each.value.memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task[each.key].arn

  container_definitions = jsonencode([{
    name         = each.key
    image        = "${var.repository_urls[each.key]}:v1"
    essential    = true
    portMappings = [{ containerPort = var.container_port, protocol = "tcp" }]
    environment = each.key == "backend" ? [
      { name = "TABLE_NAME", value = var.table_name },
      { name = "ASSETS_BUCKET", value = var.assets_bucket_name }
    ] : []
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.this[each.key].name
        awslogs-region        = var.region
        awslogs-stream-prefix = "ecs"
      }
    }
  }])
}

resource "aws_ecs_service" "this" {
  for_each        = var.services
  name            = "${var.project}-${each.key}"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.this[each.key].arn
  desired_count   = 2
  launch_type     = "FARGATE"

  health_check_grace_period_seconds = 30

  deployment_controller {
    type = "CODE_DEPLOY"
  }

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = [var.ecs_sg_id]
    assign_public_ip = true # no NAT gateway
  }

  load_balancer {
    target_group_arn = var.target_group_arns[each.key]
    container_name   = each.key
    container_port   = var.container_port
  }

  # CodeDeploy and autoscaling change these
  lifecycle {
    ignore_changes = [task_definition, load_balancer, desired_count]
  }

  depends_on = [aws_iam_role_policy_attachment.execution]
}

output "cluster_name" { value = aws_ecs_cluster.this.name }
output "service_names" { value = { for k, v in aws_ecs_service.this : k => v.name } }
output "task_families" { value = { for k, v in aws_ecs_task_definition.this : k => v.family } }
output "task_role_arns" { value = concat([aws_iam_role.execution.arn], [for r in aws_iam_role.task : r.arn]) }
