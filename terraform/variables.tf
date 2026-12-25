variable "project" {
  type        = string
  default     = "yoobee-fion"
  description = "Prefix used in resource names"
}
variable "region" {
  type    = string
  default = "ap-southeast-2"
}
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}
variable "public_subnets" {
  type        = map(string)
  description = "Availability Zone => CIDR block"
  default = {
    "ap-southeast-2a" = "10.0.1.0/24"
    "ap-southeast-2b" = "10.0.2.0/24"
  }
}
variable "services" {
  type = map(object({ cpu = number, memory = number }))
  default = {
    frontend = { cpu = 256, memory = 512 }
    backend  = { cpu = 256, memory = 512 }
  }
}
variable "container_port" {
  type    = number
  default = 3000
}
variable "alert_email" {
  type        = string
  description = "Email address subscribed to the SNS topic"
}
variable "github_repo" {
  type        = string
  description = "owner/repository"
}
variable "github_branch" {
  type    = string
  default = "main"
}
variable "saml_metadata_file" {
  type        = string
  default     = ""
  description = "Path to the Entra Federation Metadata XML. Leave empty until Step 7."
}
