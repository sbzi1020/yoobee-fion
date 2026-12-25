terraform {
  required_providers {
    aws = { source = "hashicorp/aws" }
    tls = { source = "hashicorp/tls" }
  }
}

variable "project" { type = string }
variable "services" { type = set(string) }
variable "vpc_id" { type = string }
variable "subnet_ids" { type = list(string) }
variable "alb_sg_id" { type = string }
variable "container_port" { type = number }

# no domain, so self-signed cert
resource "tls_private_key" "this" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "this" {
  private_key_pem       = tls_private_key.this.private_key_pem
  validity_period_hours = 2160
  dns_names             = ["${var.project}.example.com"]
  allowed_uses          = ["key_encipherment", "digital_signature", "server_auth"]
  subject {
    common_name = "${var.project}.example.com"
  }
}

resource "aws_acm_certificate" "this" {
  private_key      = tls_private_key.this.private_key_pem
  certificate_body = tls_self_signed_cert.this.cert_pem
}

resource "aws_lb" "this" {
  for_each                   = var.services
  name                       = "${var.project}-${each.key}-alb"
  load_balancer_type         = "application"
  internal                   = false
  security_groups            = [var.alb_sg_id]
  subnets                    = var.subnet_ids
  drop_invalid_header_fields = true
}

resource "aws_lb_target_group" "blue" {
  for_each             = var.services
  name                 = "${var.project}-${each.key}-blue"
  port                 = var.container_port
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = var.vpc_id
  deregistration_delay = 30
  health_check {
    path                = "/health"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200"
  }
}

resource "aws_lb_target_group" "green" {
  for_each             = var.services
  name                 = "${var.project}-${each.key}-green"
  port                 = var.container_port
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = var.vpc_id
  deregistration_delay = 30
  health_check {
    path                = "/health"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200"
  }
}

resource "aws_lb_listener" "https" {
  for_each          = var.services
  load_balancer_arn = aws_lb.this[each.key].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.this.arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.blue[each.key].arn
  }
  # CodeDeploy changes this
  lifecycle {
    ignore_changes = [default_action]
  }
}

resource "aws_lb_listener" "http" {
  for_each          = var.services
  load_balancer_arn = aws_lb.this[each.key].arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

output "alb_dns_names" { value = { for k, v in aws_lb.this : k => v.dns_name } }
output "alb_arn_suffixes" { value = { for k, v in aws_lb.this : k => v.arn_suffix } }
output "https_listener_arns" { value = { for k, v in aws_lb_listener.https : k => v.arn } }
output "blue_target_group_arns" {
  value      = { for k, v in aws_lb_target_group.blue : k => v.arn }
  depends_on = [aws_lb_listener.https]
}
output "blue_target_group_names" { value = { for k, v in aws_lb_target_group.blue : k => v.name } }
output "green_target_group_names" { value = { for k, v in aws_lb_target_group.green : k => v.name } }
