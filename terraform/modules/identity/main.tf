variable "saml_metadata_file" { type = string }

locals {
  enabled = var.saml_metadata_file != ""
  roles   = local.enabled ? toset(["DevOpsEngineer", "ReadOnlyAuditor"]) : toset([])

  managed_policies = {
    DevOpsEngineer  = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
    ReadOnlyAuditor = ["arn:aws:iam::aws:policy/job-function/ViewOnlyAccess", "arn:aws:iam::aws:policy/SecurityAudit"]
  }

  attachments = merge([
    for role in local.roles : { for arn in local.managed_policies[role] : "${role}|${arn}" => { role = role, arn = arn } }
  ]...)
}

resource "aws_iam_saml_provider" "entra_id" {
  count                  = local.enabled ? 1 : 0
  name                   = "AzureEntraID"
  saml_metadata_document = file(var.saml_metadata_file)
}

resource "aws_iam_role" "federated" {
  for_each             = local.roles
  name                 = each.key
  max_session_duration = 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_saml_provider.entra_id[0].arn }
      Action    = "sts:AssumeRoleWithSAML"
      Condition = { StringEquals = { "SAML:aud" = "https://signin.aws.amazon.com/saml" } }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "federated" {
  for_each   = local.attachments
  role       = aws_iam_role.federated[each.value.role].name
  policy_arn = each.value.arn
}

# read access plus run releases
resource "aws_iam_role_policy" "devops" {
  count = local.enabled ? 1 : 0
  name  = "operate-releases"
  role  = aws_iam_role.federated["DevOpsEngineer"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "ecs:UpdateService", "ecs:StopTask",
        "codepipeline:StartPipelineExecution", "codepipeline:RetryStageExecution",
        "codebuild:StartBuild",
        "codedeploy:StopDeployment", "codedeploy:ContinueDeployment"
      ]
      Resource = "*"
    }]
  })
}

output "app_role_values" {
  value = { for k, r in aws_iam_role.federated : k => "${r.arn},${aws_iam_saml_provider.entra_id[0].arn}" }
}
