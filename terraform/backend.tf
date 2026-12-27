# step 7: copy to backend.tf and add the bucket name
terraform {
  backend "s3" {
    bucket         = "yoobee-fion-tfstate-097089670190"
    key            = "global/s3/terraform.tfstate"
    region         = "ap-southeast-2"
    encrypt        = true
    dynamodb_table = "yoobee-fion-terraform-locks" # assignment asks for DynamoDB
    use_lockfile   = true                          # newer S3 locking
  }
}
