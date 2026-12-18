resource "aws_iam_role" "eventhub" {
  name = "${var.project_name}-ec2-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_instance_profile" "eventhub" {
  name = "${var.project_name}-instance-profile"
  role = aws_iam_role.eventhub.name
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.eventhub.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "eventhub_backup_write" {
  name = "${var.project_name}-backup-write"
  role = aws_iam_role.eventhub.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:AbortMultipartUpload", "s3:PutObject"]
        Resource = "${aws_s3_bucket.eventhub_backups.arn}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:DescribeKey",
          "kms:Encrypt",
          "kms:GenerateDataKey"
        ]
        Resource = aws_kms_key.eventhub_backups.arn
        Condition = {
          StringEquals = {
            "kms:ViaService" = "s3.${var.aws_region}.amazonaws.com"
          }
          ArnLike = {
            "kms:EncryptionContext:aws:s3:arn" = [
              aws_s3_bucket.eventhub_backups.arn,
              "${aws_s3_bucket.eventhub_backups.arn}/*"
            ]
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "eventhub_runtime" {
  name = "${var.project_name}-runtime-pull"
  role = aws_iam_role.eventhub.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # ECR requires a wildcard resource for registry authorization tokens.
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer"
        ]
        Resource = [
          aws_ecr_repository.backend.arn,
          aws_ecr_repository.frontend.arn
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = var.jwt_secret_arn
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:GetParameter"]
        Resource = aws_ssm_parameter.deployment_image_tag.arn
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = aws_kms_key.platform.arn
      }
    ]
  })
}
