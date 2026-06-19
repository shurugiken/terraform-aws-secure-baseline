output "bucket_id" {
  description = "Name (ID) of the created S3 bucket."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "ARN of the created S3 bucket."
  value       = aws_s3_bucket.this.arn
}

output "bucket_domain_name" {
  description = "Regional domain name of the bucket."
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}

output "iam_role_arn" {
  description = "ARN of the least-privilege IAM role scoped to the bucket."
  value       = aws_iam_role.bucket_access.arn
}

output "iam_role_name" {
  description = "Name of the least-privilege IAM role."
  value       = aws_iam_role.bucket_access.name
}
