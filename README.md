# terraform-aws-secure-baseline

## What it does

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

## Architecture

Every resource below is created with its secure setting on by default. Versioning can be suspended. The bucket is locked down at four layers (public
access, encryption at rest, TLS in transit, versioning + lifecycle). The module also creates
an IAM role whose inline policy is scoped to this one bucket's ARN.

```mermaid
flowchart TB
    consumer["Workload principal<br/>(EC2 by default — via assume_role trust policy)"]

    subgraph iam["Least-privilege IAM (scoped to THIS bucket only)"]
        role["aws_iam_role.bucket_access<br/>sts:AssumeRole → ec2.amazonaws.com"]
        policy["aws_iam_role_policy.bucket_access<br/>ListThisBucket: s3:ListBucket on bucket ARN<br/>ReadWriteObjects: s3:GetObject / PutObject / DeleteObject on bucket/*<br/>no s3:*, no Resource '*'"]
        role --> policy
    end

    subgraph s3["Secure-by-default S3 bucket — aws_s3_bucket.this"]
        pab["aws_s3_bucket_public_access_block.this<br/>all 4 settings = true<br/>(block + ignore ACLs, block + restrict public policy)"]
        enc["aws_s3_bucket_server_side_encryption_configuration.this<br/>SSE-S3 / AES256 by default<br/>SSE-KMS when kms_key_arn is set (bucket_key_enabled)"]
        ver["aws_s3_bucket_versioning.this<br/>Enabled (versioning_enabled)"]
        lifecycle["aws_s3_bucket_lifecycle_configuration.this<br/>expire noncurrent versions (noncurrent_version_expiration_days)<br/>abort incomplete multipart uploads (abort_incomplete_multipart_days)"]
        tls["aws_s3_bucket_policy.tls_only<br/>Deny s3:* when aws:SecureTransport = false<br/>(HTTPS required)"]

        pab -.protects.-> enc
        ver --> lifecycle
    end

    consumer -->|assumes| role
    policy -->|"only ListBucket + Get/Put/DeleteObject"| s3
    request["Any request"] -->|must be HTTPS| tls
    tls --> s3

    classDef secure fill:#0b3d2e,stroke:#2ecc71,color:#eafff3;
    class pab,enc,ver,lifecycle,tls secure;
```

Legend: green nodes are the always-on security controls. A caller with the role still
cannot reach the data over plain HTTP (the `tls_only` policy denies it) and cannot reach
any other bucket (the policy names this bucket's ARN only).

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

## Security rationale: why each control

**Block all public access (`aws_s3_bucket_public_access_block`, all four `true`).**
This is the highest-value control. It overrides any bucket ACL or policy that would otherwise grant public access, so a later misconfiguration cannot accidentally expose data. The four settings cover both ACL-based and policy-based public grants, for both existing and future grants.

**Server-side encryption at rest.**
Encrypting objects protects data if the underlying storage is ever accessed outside the intended path. SSE-S3 (AES256) is on at no cost and requires no key management. SSE-KMS adds an auditable key, per-key access control, and CloudTrail visibility of decrypts (at the cost of managing a key). The module defaults to SSE-S3 and lets you opt into KMS by passing a key ARN; `bucket_key_enabled` is turned on for KMS to reduce KMS request costs.

**Deny non-TLS requests (bucket policy on `aws:SecureTransport`).**
Encryption at rest does nothing for data moving over the wire. This policy denies any request not made over HTTPS, closing the in-transit gap so the two encryption controls are complementary rather than partial.

**Versioning enabled.**
Versioning preserves prior object versions, which is the practical recovery mechanism for accidental overwrites, accidental deletes, and ransomware-style tampering. Without it, an overwrite is unrecoverable.

**Lifecycle rule (expire noncurrent versions + abort incomplete multipart uploads).**
Versioning without lifecycle management means old versions accumulate forever and quietly grow your bill. The rule expires noncurrent versions after a configurable window and aborts failed multipart uploads, which otherwise leave orphaned, billable parts that are invisible in the console object list.

**Least-privilege IAM (role + bucket-scoped policy).**
The policy grants only the actions a typical workload needs (`ListBucket` on the bucket; `GetObject`/`PutObject`/`DeleteObject` on its objects) and scopes them to this bucket's ARN only (no `Resource: "*"`, no `s3:*`). This limits blast radius: a compromised credential using this role cannot read or modify any other bucket. The trust policy allows EC2 to assume the role; change the principal to match your actual workload (Lambda, ECS task, etc.).

**Consistent tagging.**
A single `tags` variable is applied to every taggable resource so ownership, environment, and cost allocation stay consistent and queryable across the estate.

## Current limitations

- This is a reference module. It does not set up access logging, MFA Delete, Object Lock, replication or CloudTrail data events, and your controls may call for them.
- Only EC2 can assume the IAM role. Lambda or ECS means editing the module.
- With your own KMS key, the bucket is encrypted but the role still needs permission to use the key.
- `bucket_name` has to be unique across all of AWS, so the example name will collide.
- Remote state and state encryption are up to the configuration that calls the module.

## What's next

- Add a `trusted_service_principal` input that defaults to EC2.
- Give the role the KMS permissions it needs when `kms_key_arn` is set.

## Verify locally

```bash
terraform fmt -check -recursive
terraform init -backend=false -input=false
terraform validate
```

## License

MIT. See [LICENSE](LICENSE).
