# yoobee-fion

My DCE04.2 assignment 1. Two small Node services on AWS ECS Fargate, built with Terraform, released with CodePipeline, and Entra ID for AWS sign in.

![Architecture](docs/architecture.png)

## Folders
- `app-frontend/`, `app-backend/`: the apps, Dockerfile and buildspec
- `terraform/`: main config and `modules/`
- `terraform/bootstrap/`: bucket and table for remote state
- `scripts/push-images.sh`: first image push

## You need
Terraform 1.10+, AWS CLI, Docker, Git.

## Deploy
```
cd terraform
cp terraform.tfvars.example terraform.tfvars   # add your email and repo
terraform init
terraform apply -target=module.ecr
cd .. && bash scripts/push-images.sh && cd terraform
terraform apply
```
Then confirm the SNS email, approve the GitHub connection and release the pipeline.
For Entra sign in, set `saml_metadata_file` and apply again.

## Check it works
- `curl -k <url>/` for both URLs from `terraform output alb_urls`
- `curl -k -X POST "<backend>/transactions?amount=25"`, then `<backend>/transactions`
- `curl -k <backend>/asset`
- `hey -z 6m -c 20 <backend>/load` to test scaling
- push a change and watch the pipeline
- sign in at myapps.microsoft.com

## Delete
`terraform destroy` in `terraform/`, then in `terraform/bootstrap/`.

## Things that are not production ready
Self-signed certificate, public subnets with no NAT, and the API has no login. Don't leave it running.
