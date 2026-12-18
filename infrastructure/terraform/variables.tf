variable "project_name" {
  description = "Short project identifier used in resource names and tags"
  type        = string
  default     = "eventhub"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,19}$", var.project_name))
    error_message = "project_name must be 3-20 lowercase letters, numbers, or hyphens, and start with a letter."
  }
}

variable "environment" {
  description = "Deployment environment tag"
  type        = string
  default     = "dev"
}

variable "aws_region" {
  description = "AWS region for the EventHub host"
  type        = string
  default     = "ap-south-1"
}

variable "vpc_cidr" {
  description = "IPv4 CIDR range for the EventHub VPC"
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR."
  }
}

variable "public_subnet_cidr" {
  description = "IPv4 CIDR range for the public EventHub host subnet"
  type        = string
  default     = "10.0.1.0/24"

  validation {
    condition     = can(cidrnetmask(var.public_subnet_cidr))
    error_message = "public_subnet_cidr must be a valid IPv4 CIDR."
  }
}

variable "private_subnet_cidr" {
  description = "IPv4 CIDR range for the isolated private subnet reserved for data services"
  type        = string
  default     = "10.0.2.0/24"

  validation {
    condition     = can(cidrnetmask(var.private_subnet_cidr))
    error_message = "private_subnet_cidr must be a valid IPv4 CIDR."
  }
}

variable "availability_zone" {
  description = "Availability zone for the public and private subnets; change it to match aws_region"
  type        = string
  default     = "ap-south-1a"
}

variable "instance_type" {
  description = "EC2 instance type for the Docker host"
  type        = string
  default     = "t3.micro"
}

variable "ami_id" {
  description = "Optional Amazon Linux 2023 AMI override; the latest matching AMI is used when null"
  type        = string
  default     = null

  validation {
    condition     = var.ami_id == null || can(regex("^ami-[0-9a-f]+$", var.ami_id))
    error_message = "ami_id must be null or a valid-looking EC2 AMI ID."
  }
}

variable "bucket_name" {
  description = "Globally unique bucket name reserved for EventHub backups"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be 3-63 lowercase letters, numbers, or hyphens and start/end with a letter or number."
  }
}

variable "jwt_secret_arn" {
  description = "ARN of a Secrets Manager SecretString containing EventHub's JWT signing secret"
  type        = string

  validation {
    condition     = can(regex("^arn:[^:]+:secretsmanager:[^:]+:[0-9]{12}:secret:.+$", var.jwt_secret_arn))
    error_message = "jwt_secret_arn must be a Secrets Manager secret ARN."
  }
}

variable "http_ingress_cidrs" {
  description = "IPv4 CIDRs allowed to reach the frontend over HTTP; set this to your own public IP/32 in terraform.tfvars"
  type        = list(string)
  default     = ["10.0.0.0/16"]

  validation {
    condition     = length(var.http_ingress_cidrs) > 0 && alltrue([for cidr in var.http_ingress_cidrs : can(cidrnetmask(cidr))])
    error_message = "http_ingress_cidrs must contain at least one valid IPv4 CIDR."
  }
}
