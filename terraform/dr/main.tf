# disaster recovery: DynamoDB export -> S3 -> Google Cloud Storage
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.0" }
    google = { source = "hashicorp/google", version = "~> 6.0" }
  }
}

provider "aws" {
  region = "ap-southeast-2"
}

provider "google" {
  project = var.gcp_project
}

variable "gcp_project" {
  type        = string
  description = "Google Cloud project ID"
}

data "aws_caller_identity" "current" {}

data "aws_dynamodb_table" "transactions" {
  name = "yoobee-fion-transactions"
}

# ---- AWS side ----
resource "aws_s3_bucket" "backup" {
  bucket        = "yoobee-fion-dr-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "backup" {
  bucket = aws_s3_bucket.backup.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "backup" {
  bucket                  = aws_s3_bucket.backup.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_dynamodb_table_export" "transactions" {
  table_arn     = data.aws_dynamodb_table.transactions.arn
  s3_bucket     = aws_s3_bucket.backup.id
  s3_prefix     = "exports"
  export_format = "DYNAMODB_JSON"
}

# ---- Google side ----
resource "google_project_service" "transfer" {
  service            = "storagetransfer.googleapis.com"
  disable_on_destroy = false
}

data "google_storage_transfer_project_service_account" "this" {
  depends_on = [google_project_service.transfer]
}

resource "google_storage_bucket" "backup" {
  name                        = "yoobee-fion-dr-${var.gcp_project}"
  location                    = "AUSTRALIA-SOUTHEAST1"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true
  versioning {
    enabled = true
  }
}

resource "google_storage_bucket_iam_member" "transfer" {
  for_each = toset(["roles/storage.legacyBucketWriter", "roles/storage.objectViewer"])
  bucket   = google_storage_bucket.backup.name
  role     = each.key
  member   = "serviceAccount:${data.google_storage_transfer_project_service_account.this.email}"
}

# Google reads S3 with a temporary role, so no AWS keys are stored
resource "aws_iam_role" "transfer" {
  name = "yoobee-fion-gcp-transfer"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = "accounts.google.com" }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = { StringEquals = { "accounts.google.com:sub" = data.google_storage_transfer_project_service_account.this.subject_id } }
    }]
  })
}

resource "aws_iam_role_policy" "transfer" {
  name = "read-backup-bucket"
  role = aws_iam_role.transfer.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["s3:ListBucket", "s3:GetBucketLocation"], Resource = aws_s3_bucket.backup.arn },
      { Effect = "Allow", Action = ["s3:GetObject"], Resource = "${aws_s3_bucket.backup.arn}/*" }
    ]
  })
}

resource "google_storage_transfer_job" "s3_to_gcs" {
  description = "yoobee-fion S3 backup to GCS"

  transfer_spec {
    aws_s3_data_source {
      bucket_name = aws_s3_bucket.backup.id
      role_arn    = aws_iam_role.transfer.arn
    }
    gcs_data_sink {
      bucket_name = google_storage_bucket.backup.name
    }
  }

  depends_on = [
    aws_iam_role_policy.transfer,
    google_storage_bucket_iam_member.transfer,
    aws_dynamodb_table_export.transactions,
  ]
}

output "gcs_bucket" {
  value = google_storage_bucket.backup.name
}
output "s3_backup_bucket" {
  value = aws_s3_bucket.backup.id
}
output "transfer_job" {
  value = google_storage_transfer_job.s3_to_gcs.name
}
