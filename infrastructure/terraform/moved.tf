moved {
  from = aws_vpc.ems
  to   = aws_vpc.eventhub
}

moved {
  from = aws_subnet.public
  to   = aws_subnet.eventhub_public
}

moved {
  from = aws_internet_gateway.ems
  to   = aws_internet_gateway.eventhub
}

moved {
  from = aws_instance.ems
  to   = aws_instance.eventhub
}

moved {
  from = aws_security_group.ems_web
  to   = aws_security_group.eventhub_web
}

moved {
  from = aws_iam_role.ems
  to   = aws_iam_role.eventhub
}

moved {
  from = aws_iam_role_policy.ems
  to   = aws_iam_role_policy.eventhub_backup_write
}

moved {
  from = aws_s3_bucket.ems_documents
  to   = aws_s3_bucket.eventhub_backups
}

moved {
  from = aws_s3_bucket_public_access_block.ems
  to   = aws_s3_bucket_public_access_block.eventhub_backups
}
