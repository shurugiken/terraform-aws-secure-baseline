terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"

  # These settings let `terraform validate` and `plan` run without real
  # credentials. Remove them for a real apply.
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

module "secure_bucket" {
  source = "../../"

  bucket_name   = "example-secure-baseline-bucket"
  iam_role_name = "example-bucket-access"

  # SSE-S3 (AES256) is used because no kms_key_arn is provided.
  # Pass kms_key_arn = "arn:aws:kms:..." to switch to SSE-KMS.

  tags = {
    Environment = "dev"
    Owner       = "platform-team"
    ManagedBy   = "terraform"
  }
}

output "bucket_arn" {
  description = "ARN of the bucket created by the module."
  value       = module.secure_bucket.bucket_arn
}

output "iam_role_arn" {
  description = "ARN of the least-privilege IAM role created by the module."
  value       = module.secure_bucket.iam_role_arn
}
