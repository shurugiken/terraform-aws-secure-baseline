variable "bucket_name" {
  description = "Name of the S3 bucket to create. Must be globally unique and DNS-compliant (3-63 chars, lowercase)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be 3-63 chars, lowercase, and contain only letters, numbers, hyphens, and dots."
  }
}

variable "kms_key_arn" {
  description = "ARN of a KMS key to use for SSE-KMS encryption. If null, SSE-S3 (AES256) is used instead."
  type        = string
  default     = null
}

variable "versioning_enabled" {
  description = "Whether to enable object versioning on the bucket. Recommended for recovery from accidental deletes/overwrites."
  type        = bool
  default     = true
}

variable "noncurrent_version_expiration_days" {
  description = "Number of days after which noncurrent object versions are permanently deleted by the lifecycle rule."
  type        = number
  default     = 90

  validation {
    condition     = var.noncurrent_version_expiration_days > 0
    error_message = "noncurrent_version_expiration_days must be greater than 0."
  }
}

variable "abort_incomplete_multipart_days" {
  description = "Number of days after which incomplete multipart uploads are aborted and their parts deleted."
  type        = number
  default     = 7

  validation {
    condition     = var.abort_incomplete_multipart_days > 0
    error_message = "abort_incomplete_multipart_days must be greater than 0."
  }
}

variable "iam_role_name" {
  description = "Name of the IAM role to create with least-privilege access to the bucket."
  type        = string
  default     = "secure-baseline-bucket-access"
}

variable "tags" {
  description = "Map of tags applied consistently to all taggable resources."
  type        = map(string)
  default = {
    ManagedBy = "terraform"
    Module    = "terraform-aws-secure-baseline"
  }
}
