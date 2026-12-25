variable "project" { type = string }

data "aws_caller_identity" "current" {}

locals {
  buckets = {
    artifacts = "${var.project}-artifacts-${data.aws_caller_identity.current.account_id}"
    assets    = "${var.project}-assets-${data.aws_caller_identity.current.account_id}"
  }
}

resource "aws_s3_bucket" "this" {
  for_each      = local.buckets
  bucket        = each.value
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each                = aws_s3_bucket.this
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_object" "welcome" {
  bucket  = aws_s3_bucket.this["assets"].id
  key     = "welcome.txt"
  content = "Hello from the private application assets bucket."
}

resource "aws_dynamodb_table" "transactions" {
  name         = "${var.project}-transactions"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"
  attribute {
    name = "id"
    type = "S"
  }
  point_in_time_recovery {
    enabled = true
  }
  server_side_encryption {
    enabled = true
  }
}

output "artifact_bucket_name" { value = aws_s3_bucket.this["artifacts"].bucket }
output "artifact_bucket_arn" { value = aws_s3_bucket.this["artifacts"].arn }
output "assets_bucket_name" { value = aws_s3_bucket.this["assets"].bucket }
output "assets_bucket_arn" { value = aws_s3_bucket.this["assets"].arn }
output "table_name" { value = aws_dynamodb_table.transactions.name }
output "table_arn" { value = aws_dynamodb_table.transactions.arn }
