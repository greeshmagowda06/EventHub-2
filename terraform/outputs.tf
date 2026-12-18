output "vpc_id" {
  value = aws_vpc.eventhub.id
}

output "public_subnet_id" {
  value = aws_subnet.eventhub_public.id
}

output "private_subnet_id" {
  value = aws_subnet.private.id
}

output "instance_id" {
  value = aws_instance.eventhub.id
}

output "instance_public_ip" {
  description = "Public address for the EventHub HTTP frontend"
  value       = aws_instance.eventhub.public_ip
}

output "instance_public_dns" {
  description = "Public DNS name for the EventHub HTTP frontend"
  value       = aws_instance.eventhub.public_dns
}

output "ssm_connect_command" {
  description = "Connect without opening SSH to the internet"
  value       = "aws ssm start-session --target ${aws_instance.eventhub.id} --region ${var.aws_region}"
}

output "security_group_id" {
  value = aws_security_group.eventhub_web.id
}

output "storage_bucket" {
  description = "Private, versioned bucket reserved for EventHub backups"
  value       = aws_s3_bucket.eventhub_backups.id
}

output "aws_region" {
  description = "AWS region used by the deployment"
  value       = var.aws_region
}

output "backend_ecr_repository" {
  description = "ECR repository URI for the EventHub backend image"
  value       = aws_ecr_repository.backend.repository_url
}

output "frontend_ecr_repository" {
  description = "ECR repository URI for the EventHub frontend image"
  value       = aws_ecr_repository.frontend.repository_url
}

output "deployment_image_tag_parameter" {
  description = "SSM parameter containing the immutable image tag deployed by the instance"
  value       = aws_ssm_parameter.deployment_image_tag.name
}
