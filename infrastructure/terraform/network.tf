
resource "aws_vpc" "eventhub" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.project_name}-vpc" }
}

resource "aws_subnet" "eventhub_public" {
  vpc_id                  = aws_vpc.eventhub.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.project_name}-public-subnet" }
}

resource "aws_subnet" "private" {
  vpc_id                  = aws_vpc.eventhub.id
  cidr_block              = var.private_subnet_cidr
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.project_name}-private-subnet" }
}

resource "aws_internet_gateway" "eventhub" {
  vpc_id = aws_vpc.eventhub.id
  tags   = { Name = "${var.project_name}-igw" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.eventhub.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.eventhub.id
  }
  tags = { Name = "${var.project_name}-public-route-table" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.eventhub_public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.eventhub.id
  tags   = { Name = "${var.project_name}-private-route-table" }
}

resource "aws_route_table_association" "private" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}

# Lock down the VPC's default security group (no inbound, no outbound).
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.eventhub.id
  tags   = { Name = "${var.project_name}-default-sg-locked" }
}

resource "aws_cloudwatch_log_group" "vpc_flow" {
  name              = "/${var.project_name}/vpc-flow-logs"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.platform.arn
}

resource "aws_iam_role" "vpc_flow" {
  name = "${var.project_name}-vpc-flow-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "vpc_flow" {
  name = "${var.project_name}-vpc-flow-write"
  role = aws_iam_role.vpc_flow.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
      Resource = "${aws_cloudwatch_log_group.vpc_flow.arn}:*"
    }]
  })
}

resource "aws_flow_log" "vpc" {
  vpc_id          = aws_vpc.eventhub.id
  traffic_type    = "ALL"
  iam_role_arn    = aws_iam_role.vpc_flow.arn
  log_destination = aws_cloudwatch_log_group.vpc_flow.arn
}
