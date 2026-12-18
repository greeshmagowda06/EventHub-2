resource "aws_security_group" "eventhub_web" {
  name        = "${var.project_name}-web"
  description = "Public HTTP access to EventHub frontend; backend and database remain private"
  vpc_id      = aws_vpc.eventhub.id

  ingress {
    description = "EventHub frontend HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = var.http_ingress_cidrs
  }

  egress {
    description = "HTTPS for AWS APIs, container registries, and package updates"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
