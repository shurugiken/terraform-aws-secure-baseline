# terraform-aws-secure-baseline

A small, reusable Terraform module that provisions a **hardened AWS S3 bucket** plus a **least-privilege IAM role** scoped to that bucket. It is a reference implementation of a secure-by-default storage baseline you can drop into a larger configuration.

> This repo is a learning/reference module. It is written to be correct and `terraform validate`-clean, but you should review every control against your own requirements before applying it to real infrastructure.

## Why this exists

Most S3 data-exposure incidents come from defaults: a bucket left public, no encryption configured, no versioning to recover from a bad overwrite, or an IAM policy with `s3:*` on `*`. This module encodes the boring-but-correct settings in one place so they are consistent and reviewable, instead of being clicked together by hand each time.

## What it creates

- An S3 bucket with:
  - **Server-side encryption** at rest (SSE-S3 / AES256 by default, or SSE-KMS if you pass a key ARN)
  - **All public access blocked** (`aws_s3_bucket_public_access_block`, all four settings `true`)
  - **Versioning enabled**
  - A **lifecycle rule** that expires noncurrent versions and aborts incomplete multipart uploads
  - A **bucket policy that denies non-TLS (HTTP) requests**
- A **least-privilege IAM role + inline policy** scoped to that one bucket's ARN (no resource wildcards across accounts/buckets)
- **Consistent tags** applied to all taggable resources via a single `tags` variable

## Requirements

| Name      | Version   |
| --------- | --------- |
| terraform | >= 1.5    |
| aws       | ~> 5.0    |

No AWS credentials are required to `fmt`, `init -backend=false`, or `validate`. Credentials are only needed for `plan`/`apply`.

## Usage

```hcl
module "secure_bucket" {
  source = "github.com/shurugiken/terraform-aws-secure-baseline"

  bucket_name   = "my-app-secure-bucket"
  iam_role_name = "my-app-bucket-access"

  # Optional: use SSE-KMS instead of SSE-S3
  # kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/YOUR_KEY_ID"

  tags = {
    Environment = "prod"
    Owner       = "platform-team"
    ManagedBy   = "terraform"
  }
}
```

A complete, runnable-to-`validate` example lives in [`examples/basic`](examples/basic).

## Inputs

| Name                                 | Description                                                              | Type          | Default                              |
| ------------------------------------ | ------------------------------------------------------------------------ | ------------- | ------------------------------------ |
| `bucket_name`                        | Globally-unique, DNS-compliant bucket name                              | `string`      | n/a (required)                       |
| `kms_key_arn`                        | KMS key ARN for SSE-KMS; if `null`, SSE-S3 (AES256) is used             | `string`      | `null`                               |
| `versioning_enabled`                 | Enable object versioning                                                 | `bool`        | `true`                               |
| `noncurrent_version_expiration_days` | Days before noncurrent versions are deleted                              | `number`      | `90`                                 |
| `abort_incomplete_multipart_days`    | Days before incomplete multipart uploads are aborted                    | `number`      | `7`                                  |
| `iam_role_name`                      | Name of the least-privilege IAM role                                     | `string`      | `"secure-baseline-bucket-access"`    |
| `tags`                               | Tags applied to all taggable resources                                   | `map(string)` | `{ ManagedBy, Module }`              |

## Outputs

| Name                 | Description                                  |
| -------------------- | -------------------------------------------- |
| `bucket_id`          | Bucket name (ID)                             |
| `bucket_arn`         | Bucket ARN                                   |
| `bucket_domain_name` | Regional domain name                         |
| `iam_role_arn`       | ARN of the least-privilege IAM role          |
| `iam_role_name`      | Name of the least-privilege IAM role         |

## Security rationale — why each control

**Block all public access (`aws_s3_bucket_public_access_block`, all four `true`).**
This is the highest-value control. It overrides any bucket ACL or policy that would otherwise grant public access, so a later misconfiguration cannot accidentally expose data. The four settings cover both ACL-based and policy-based public grants, for both existing and future grants.

**Server-side encryption at rest.**
Encrypting objects protects data if the underlying storage is ever accessed outside the intended path. SSE-S3 (AES256) is on at no cost and requires no key management. SSE-KMS adds an auditable key, per-key access control, and CloudTrail visibility of decrypts — at the cost of managing a key. The module defaults to SSE-S3 and lets you opt into KMS by passing a key ARN; `bucket_key_enabled` is turned on for KMS to reduce KMS request costs.

**Deny non-TLS requests (bucket policy on `aws:SecureTransport`).**
Encryption at rest does nothing for data moving over the wire. This policy denies any request not made over HTTPS, closing the in-transit gap so the two encryption controls are complementary rather than partial.

**Versioning enabled.**
Versioning preserves prior object versions, which is the practical recovery mechanism for accidental overwrites, accidental deletes, and ransomware-style tampering. Without it, an overwrite is unrecoverable.

**Lifecycle rule (expire noncurrent versions + abort incomplete multipart uploads).**
Versioning without lifecycle management means old versions accumulate forever and quietly grow your bill. The rule expires noncurrent versions after a configurable window and aborts failed multipart uploads, which otherwise leave orphaned, billable parts that are invisible in the console object list.

**Least-privilege IAM (role + bucket-scoped policy).**
The policy grants only the actions a typical workload needs (`ListBucket` on the bucket; `GetObject`/`PutObject`/`DeleteObject` on its objects) and scopes them to this bucket's ARN only — no `Resource: "*"`, no `s3:*`. This limits blast radius: a compromised credential using this role cannot read or modify any other bucket. The trust policy allows EC2 to assume the role; change the principal to match your actual workload (Lambda, ECS task, etc.).

**Consistent tagging.**
A single `tags` variable is applied to every taggable resource so ownership, environment, and cost allocation stay consistent and queryable across the estate.

## Limitations

- This is a **reference module**, not a turnkey compliance package. It does not configure server access logging, an MFA-delete policy, Object Lock / WORM, replication, or a dedicated CloudTrail data-event trail — all of which may be required depending on your controls.
- The IAM trust policy defaults to the **EC2 service principal**. Adjust it for your real consumer before applying.
- `bucket_name` must be **globally unique**; the example name will collide if applied as-is.
- No remote backend or state encryption is configured here — that belongs in the root configuration that consumes the module.

## Verify locally

```bash
terraform fmt -check -recursive
terraform init -backend=false -input=false
terraform validate
```

## License

MIT — see [LICENSE](LICENSE).
