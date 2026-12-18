data "aws_ami" "amazon_linux_2023" {
  count       = var.ami_id == null ? 1 : 0
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_ssm_parameter" "deployment_image_tag" {
  name        = "/${var.project_name}/deployment/image-tag"
  description = "Immutable EventHub image tag selected for deployment"
  type        = "SecureString"
  key_id      = aws_kms_key.platform.arn
  value       = "bootstrap"

  lifecycle {
    # Release publishing updates the selected tag outside Terraform.
    ignore_changes = [value]
  }
}

resource "aws_instance" "eventhub" {
  #checkov:skip=CKV_AWS_88:Accepted lab risk. The single host serves the frontend directly; a load balancer and NAT gateway add cost.
  ami                    = var.ami_id != null ? var.ami_id : data.aws_ami.amazon_linux_2023[0].id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.eventhub_public.id
  vpc_security_group_ids = [aws_security_group.eventhub_web.id]
  # Internet-facing frontend; the security group permits only HTTP, not SSH or API/database ports.
  associate_public_ip_address = true
  monitoring                  = true
  ebs_optimized               = true
  iam_instance_profile        = aws_iam_instance_profile.eventhub.name
  user_data_replace_on_change = false

  user_data = <<-EOF
    #!/bin/bash
    set -euxo pipefail
    dnf update -y
    dnf install -y docker awscli-2
    systemctl enable --now docker
    usermod -aG docker ec2-user

    cat > /usr/local/bin/eventhub-deploy <<'DEPLOY_SCRIPT'
    #!/bin/bash
    set -euo pipefail
    AWS_REGION="${var.aws_region}"
    IMAGE_TAG_PARAMETER="${aws_ssm_parameter.deployment_image_tag.name}"
    SECRET_ARN="${var.jwt_secret_arn}"
    IMAGE_TAG="$(aws ssm get-parameter \
      --name "$IMAGE_TAG_PARAMETER" \
      --query 'Parameter.Value' \
      --output text \
      --region "$AWS_REGION")"
    test -n "$IMAGE_TAG"
    BACKEND_IMAGE="${aws_ecr_repository.backend.repository_url}:$IMAGE_TAG"
    FRONTEND_IMAGE="${aws_ecr_repository.frontend.repository_url}:$IMAGE_TAG"
    REGISTRY="$(printf '%s' "$BACKEND_IMAGE" | cut -d/ -f1)"

    aws ecr get-login-password --region "$AWS_REGION" |
      docker login --username AWS --password-stdin "$REGISTRY"
    docker pull "$BACKEND_IMAGE"
    docker pull "$FRONTEND_IMAGE"

    TOKEN="$(curl -fsS -X PUT \
      -H 'X-aws-ec2-metadata-token-ttl-seconds: 21600' \
      http://169.254.169.254/latest/api/token)"
    PUBLIC_HOST="$(curl -fsS \
      -H "X-aws-ec2-metadata-token: $TOKEN" \
      http://169.254.169.254/latest/meta-data/public-hostname)"
    JWT_SECRET="$(aws secretsmanager get-secret-value \
      --secret-id "$SECRET_ARN" \
      --query SecretString \
      --output text \
      --region "$AWS_REGION")"
    test -n "$JWT_SECRET"

    install -d -m 0700 /run/eventhub
    {
      printf 'NODE_ENV=production\n'
      printf 'PORT=5000\n'
      printf 'HOST=0.0.0.0\n'
      printf 'MONGO_URI=mongodb://mongodb:27017/eventhub\n'
      printf 'JWT_SECRET=%s\n' "$JWT_SECRET"
      printf 'CLIENT_URL=http://%s\n' "$PUBLIC_HOST"
    } > /run/eventhub/backend.env
    chmod 0600 /run/eventhub/backend.env
    unset JWT_SECRET

    docker network inspect eventhub-backend >/dev/null 2>&1 ||
      docker network create --internal eventhub-backend
    docker network inspect eventhub-frontend >/dev/null 2>&1 ||
      docker network create eventhub-frontend
    docker volume create eventhub_mongodb >/dev/null
    docker pull mongo:7
    if ! docker ps --format '{{.Names}}' | grep -qx eventhub-mongodb; then
      docker rm -f eventhub-mongodb >/dev/null 2>&1 || true
      docker run -d \
        --restart unless-stopped \
        --name eventhub-mongodb \
        --network eventhub-backend \
        --network-alias mongodb \
        --volume eventhub_mongodb:/data/db \
        mongo:7
    fi

    for attempt in $(seq 1 60); do
      if docker exec eventhub-mongodb mongosh --quiet \
        --eval 'db.adminCommand({ ping: 1 })' >/dev/null 2>&1; then
        break
      fi
      sleep 2
    done
    docker exec eventhub-mongodb mongosh --quiet \
      --eval 'db.adminCommand({ ping: 1 })' >/dev/null

    docker rm -f eventhub-backend eventhub-frontend >/dev/null 2>&1 || true
    docker run -d \
      --restart unless-stopped \
      --name eventhub-backend \
      --network eventhub-backend \
      --network-alias backend \
      --security-opt no-new-privileges:true \
      --cap-drop ALL \
      --pids-limit 256 \
      --env-file /run/eventhub/backend.env \
      "$BACKEND_IMAGE"
    docker network connect --alias backend eventhub-frontend eventhub-backend
    docker run -d \
      --restart unless-stopped \
      --name eventhub-frontend \
      --network eventhub-frontend \
      --publish 80:8080 \
      --security-opt no-new-privileges:true \
      --cap-drop ALL \
      --pids-limit 128 \
      "$FRONTEND_IMAGE"
    DEPLOY_SCRIPT
    chmod 0750 /usr/local/bin/eventhub-deploy

    cat > /etc/systemd/system/eventhub-deploy.service <<'SERVICE'
    [Unit]
    Description=Deploy EventHub containers from Amazon ECR
    Wants=network-online.target
    After=network-online.target docker.service
    Requires=docker.service

    [Service]
    Type=oneshot
    TimeoutStartSec=900
    ExecStart=/usr/local/bin/eventhub-deploy

    [Install]
    WantedBy=multi-user.target
    SERVICE
    systemctl daemon-reload
    systemctl enable --now eventhub-deploy.service
  EOF

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  depends_on = [
    aws_iam_role_policy_attachment.ssm_core,
    aws_iam_role_policy.eventhub_backup_write,
    aws_iam_role_policy.eventhub_runtime
  ]

  tags = { Name = "${var.project_name}-docker-host" }
}
