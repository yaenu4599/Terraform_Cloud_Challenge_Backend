# S3 module

The private bucket that holds the website files (`index.html`, images). Nobody reaches it directly: visitors only get the files through CloudFront, which reads them with Origin Access Control (OAC).

This module only builds the bucket. The website files get into it from the separate frontend repository with `aws s3 sync`, which is covered as the last step of the whole project.

## resources

| resource | what it does |
| --- | --- |
| `aws_s3_bucket.main` | the bucket, with `force_destroy = true` |
| `aws_s3_bucket_versioning.main` | versioning, so an overwritten or deleted file can be restored |
| `aws_s3_bucket_server_side_encryption_configuration.main` | SSE-S3 (`AES256`), same as the [backend bucket](../../additional_docs/preparation.md#backend-bucket) |
| `aws_s3_bucket_public_access_block.main` | blocks every kind of public access |
| `aws_s3_bucket_policy.main` | lets only this one CloudFront distribution read the files |

- **`force_destroy`:** lets `terraform destroy` delete the bucket even if it still has files in it, including all their versions. Handy while testing. In production you'd turn it off, so a destroy can't delete the website files.
- **Bucket policy:** allows only `s3:GetObject`, only for the CloudFront service, and only if the request comes from this distribution (`AWS:SourceArn`). Another distribution, even in the same account, can't read the bucket.

## inputs

| variable | from | description |
| --- | --- | --- |
| `general_tags` | root `local.general_tags` | [tags](../../additional_docs/preparation.md#tags) for every resource |
| `environment` | root `var.environment` | used in the bucket's `Name` tag |
| `bucket_main` | root `var.bucket_main` | the bucket name, globally unique |
| `cloudfront_arn` | `module.cloudfront.cloudfront_arn` | the distribution allowed by the bucket policy |

## outputs

| output | used by |
| --- | --- |
| `main_bucket_regional_domain_name` | the CloudFront module, as the origin |
| `main_bucket_arn`, `main_bucket_name`, `main_bucket_id` | currently not used outside the module |

## S3 and CloudFront depend on each other

The S3 module needs the ARN of the distribution for its bucket policy, and the CloudFront module needs the domain of the bucket for its origin. That looks like a loop, but Terraform resolves dependencies per resource, not per module: the bucket gets created first, then the distribution, then the bucket policy.

## permissions

The permissions Terraform needs for this module are in [S3Policy.json](S3Policy.json). Replace `<your-bucket-name>` with the value of `bucket_main`. Create it as a managed policy, so it can be attached to both `terraform-local` and the [OIDC role](../../additional_docs/github-actions.md#oidc-role).

| statement | on | why |
| --- | --- | --- |
| `CreateWebsiteBucket` | the bucket | create the bucket with its tags |
| `ConfigureAndDeleteWebsiteBucket` | the bucket | set versioning, encryption, public access block and bucket policy, change tags, delete the bucket on `destroy` |
| `ReadWebsiteBucketSettings` | the bucket | read the bucket's settings on every `plan` and list all object versions for `force_destroy` |
| `EmptyWebsiteBucketOnDestroy` | the objects (`/*`) | empty the bucket on `destroy` (`force_destroy`) |
| `DenyRemovingOwnershipTags` | `*` (deny) | the `ManagedBy` and `Project` tags can't be removed with `s3:UntagResource`, see [protecting the tags](../../additional_docs/preparation.md#protecting-the-tags) |

- Everything is limited to this one bucket, so the policy can't touch other buckets in the account.
- This policy is only for Terraform. Uploading the website files with `aws s3 sync` needs its own permissions in the frontend repository.
- `ReadWebsiteBucketSettings` is long because the AWS provider reads every bucket setting when it refreshes the bucket, even the ones the module doesn't set (CORS, website, logging, ...).
- The tag protection has a gap in S3: `s3:PutBucketTagging` replaces all tags of a bucket at once and doesn't support the `aws:TagKeys` condition, so it could still drop the two tags.
- Without `force_destroy`, `EmptyWebsiteBucketOnDestroy` and `s3:ListBucketVersions` aren't needed.
- Tag conditions (e.g. only allow creating buckets with `ManagedBy = terraform`) can be added on top, but `aws:RequestTag` only works on requests that send tags, like `CreateBucket` or `TagResource`, not on the other actions.
