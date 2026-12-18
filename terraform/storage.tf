resource "aws_kms_key" "eventhub_backups" {
  description             = "Encryption key for the EventHub backup bucket"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  tags                    = { Name = "${var.project_name}-backups" }
}

resource "aws_kms_alias" "eventhub_backups" {
  name          = "alias/${var.project_name}-backups"
  target_key_id = aws_kms_key.eventhub_backups.key_id
}

resource "aws_s3_bucket" "eventhub_backups" {
  bucket        = var.bucket_name
  force_destroy = false
  tags          = { Name = "${var.project_name}-backups" }
}

resource "aws_s3_bucket_public_access_block" "eventhub_backups" {
  bucket                  = aws_s3_bucket.eventhub_backups.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "eventhub_backups" {
  bucket = aws_s3_bucket.eventhub_backups.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.eventhub_backups.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "eventhub_backups" {
  bucket = aws_s3_bucket.eventhub_backups.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_policy" "eventhub_backups_tls" {
  bucket = aws_s3_bucket.eventhub_backups.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource = [
        aws_s3_bucket.eventhub_backups.arn,
        "${aws_s3_bucket.eventhub_backups.arn}/*"
      ]
      Condition = {
        Bool = {
          "aws:SecureTransport" = "false"
        }
      }
    }]
  })
}
