variable "project" { type = string }
variable "services" { type = set(string) }
variable "github_repo" { type = string }
variable "github_branch" { type = string }
variable "artifact_bucket_name" { type = string }
variable "artifact_bucket_arn" { type = string }
variable "repository_urls" { type = map(string) }
variable "repository_arns" { type = list(string) }
variable "cluster_name" { type = string }
variable "service_names" { type = map(string) }
variable "task_families" { type = map(string) }
variable "task_role_arns" { type = list(string) }
variable "listener_arns" { type = map(string) }
variable "blue_target_group_names" { type = map(string) }
variable "green_target_group_names" { type = map(string) }
variable "sns_topic_arn" { type = string }

resource "aws_codestarconnections_connection" "github" {
  name          = "${var.project}-github"
  provider_type = "GitHub"
}

data "aws_iam_policy_document" "assume" {
  for_each = toset(["codebuild", "codedeploy", "codepipeline"])
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["${each.key}.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  for_each           = data.aws_iam_policy_document.assume
  name               = "${var.project}-${each.key}"
  assume_role_policy = each.value.json
}

resource "aws_iam_role_policy" "codebuild" {
  name = "build-and-push"
  role = aws_iam_role.this["codebuild"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"], Resource = "arn:aws:logs:*:*:log-group:/aws/codebuild/${var.project}-*" },
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken", "ecs:DescribeTaskDefinition"], Resource = "*" },
      {
        Effect   = "Allow"
        Action   = ["ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
        Resource = var.repository_arns
      },
      { Effect = "Allow", Action = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"], Resource = "${var.artifact_bucket_arn}/*" }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "codedeploy" {
  role       = aws_iam_role.this["codedeploy"].name
  policy_arn = "arn:aws:iam::aws:policy/AWSCodeDeployRoleForECS"
}

resource "aws_iam_role_policy" "codepipeline" {
  name = "orchestrate-release"
  role = aws_iam_role.this["codepipeline"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketVersioning"], Resource = [var.artifact_bucket_arn, "${var.artifact_bucket_arn}/*"] },
      { Effect = "Allow", Action = ["codestar-connections:UseConnection"], Resource = aws_codestarconnections_connection.github.arn },
      { Effect = "Allow", Action = ["codebuild:StartBuild", "codebuild:BatchGetBuilds"], Resource = [for p in aws_codebuild_project.this : p.arn] },
      {
        Effect   = "Allow"
        Action   = ["codedeploy:CreateDeployment", "codedeploy:GetDeployment", "codedeploy:GetDeploymentConfig", "codedeploy:GetApplication", "codedeploy:GetApplicationRevision", "codedeploy:RegisterApplicationRevision"]
        Resource = "*"
      },
      { Effect = "Allow", Action = ["ecs:RegisterTaskDefinition", "ecs:TagResource"], Resource = "*" },
      {
        Effect    = "Allow"
        Action    = "iam:PassRole"
        Resource  = var.task_role_arns
        Condition = { StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" } }
      }
    ]
  })
}

resource "aws_codebuild_project" "this" {
  for_each     = var.services
  name         = "${var.project}-${each.key}"
  service_role = aws_iam_role.this["codebuild"].arn

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    compute_type    = "BUILD_GENERAL1_SMALL"
    image           = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    type            = "LINUX_CONTAINER"
    privileged_mode = true # required for docker build

    environment_variable {
      name  = "REPOSITORY_URL"
      value = var.repository_urls[each.key]
    }
    environment_variable {
      name  = "TASK_FAMILY"
      value = var.task_families[each.key]
    }
    environment_variable {
      name  = "CONTAINER_NAME"
      value = each.key
    }
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = "app-${each.key}/buildspec.yml"
  }
}

resource "aws_codedeploy_app" "this" {
  for_each         = var.services
  name             = "${var.project}-${each.key}"
  compute_platform = "ECS"
}

resource "aws_codedeploy_deployment_group" "this" {
  for_each               = var.services
  app_name               = aws_codedeploy_app.this[each.key].name
  deployment_group_name  = "${var.project}-${each.key}-dg"
  service_role_arn       = aws_iam_role.this["codedeploy"].arn
  deployment_config_name = "CodeDeployDefault.ECSLinear10PercentEvery1Minutes"

  deployment_style {
    deployment_option = "WITH_TRAFFIC_CONTROL"
    deployment_type   = "BLUE_GREEN"
  }

  blue_green_deployment_config {
    deployment_ready_option {
      action_on_timeout = "CONTINUE_DEPLOYMENT"
    }
    terminate_blue_instances_on_deployment_success {
      action                           = "TERMINATE"
      termination_wait_time_in_minutes = 5
    }
  }

  auto_rollback_configuration {
    enabled = true
    events  = ["DEPLOYMENT_FAILURE"]
  }

  ecs_service {
    cluster_name = var.cluster_name
    service_name = var.service_names[each.key]
  }

  load_balancer_info {
    target_group_pair_info {
      prod_traffic_route {
        listener_arns = [var.listener_arns[each.key]]
      }
      target_group {
        name = var.blue_target_group_names[each.key]
      }
      target_group {
        name = var.green_target_group_names[each.key]
      }
    }
  }

  depends_on = [aws_iam_role_policy_attachment.codedeploy]
}

resource "aws_codepipeline" "this" {
  name          = "${var.project}-pipeline"
  role_arn      = aws_iam_role.this["codepipeline"].arn
  pipeline_type = "V2"

  artifact_store {
    type     = "S3"
    location = var.artifact_bucket_name
  }

  stage {
    name = "Source"
    action {
      name             = "GitHub"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeStarSourceConnection"
      version          = "1"
      output_artifacts = ["source"]
      configuration = {
        ConnectionArn    = aws_codestarconnections_connection.github.arn
        FullRepositoryId = var.github_repo
        BranchName       = var.github_branch
      }
    }
  }

  # same run_order = run in parallel
  stage {
    name = "Build"
    dynamic "action" {
      for_each = var.services
      content {
        name             = "Build-${action.value}"
        category         = "Build"
        owner            = "AWS"
        provider         = "CodeBuild"
        version          = "1"
        run_order        = 1
        input_artifacts  = ["source"]
        output_artifacts = ["build_${action.value}"]
        configuration = {
          ProjectName = aws_codebuild_project.this[action.value].name
        }
      }
    }
  }

  stage {
    name = "Deploy"
    dynamic "action" {
      for_each = var.services
      content {
        name            = "Deploy-${action.value}"
        category        = "Deploy"
        owner           = "AWS"
        provider        = "CodeDeployToECS"
        version         = "1"
        run_order       = 1
        input_artifacts = ["build_${action.value}"]
        configuration = {
          ApplicationName                = aws_codedeploy_app.this[action.value].name
          DeploymentGroupName            = aws_codedeploy_deployment_group.this[action.value].deployment_group_name
          TaskDefinitionTemplateArtifact = "build_${action.value}"
          TaskDefinitionTemplatePath     = "taskdef.json"
          AppSpecTemplateArtifact        = "build_${action.value}"
          AppSpecTemplatePath            = "appspec.yaml"
          Image1ArtifactName             = "build_${action.value}"
          Image1ContainerName            = "IMAGE1_NAME"
        }
      }
    }
  }

  depends_on = [aws_iam_role_policy.codepipeline, aws_iam_role_policy.codebuild]
}

# email me when something fails
resource "aws_cloudwatch_event_rule" "failures" {
  for_each = {
    pipeline = {
      source      = ["aws.codepipeline"]
      detail-type = ["CodePipeline Pipeline Execution State Change"]
      detail      = { state = ["FAILED"], pipeline = [aws_codepipeline.this.name] }
    }
    deploy = {
      source      = ["aws.codedeploy"]
      detail-type = ["CodeDeploy Deployment State-change Notification"]
      detail      = { state = ["FAILURE"], application = [for a in aws_codedeploy_app.this : a.name] }
    }
  }
  name          = "${var.project}-${each.key}-failed"
  event_pattern = jsonencode(each.value)
}

resource "aws_cloudwatch_event_target" "failures" {
  for_each = aws_cloudwatch_event_rule.failures
  rule     = each.value.name
  arn      = var.sns_topic_arn
}
