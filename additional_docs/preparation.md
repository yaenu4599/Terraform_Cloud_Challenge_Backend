# Preparation

The foundation before any resource gets built: tooling, local credentials, the hosted zone, the remote state and the root configuration.

- [requirements](#requirements)
- [local credentials](#local-credentials)
- [hosted zone](#hosted-zone)
- [backend bucket](#backend-bucket)
- [root configuration](#root-configuration)

The IAM policies in this folder are least-privilege examples. I built my policies by running Terraform and adding exactly the action and resource from each `AccessDenied` error. If an action is missing for you, the error names it.

## requirements

| tool | version | install |
| --- | --- | --- |
| Terraform | `~> 1.17.0` (pinned in [provider.tf](../provider.tf), `init` fails with any other version) | [install guide](https://developer.hashicorp.com/terraform/install) |
| AWS CLI | v2 | [install guide](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) |

## local credentials

Optional. GitHub Actions has its own credentials, but without local ones every little test means commit and push. With them, `terraform plan` runs locally.

1. Create an IAM user `terraform-local` **without any permissions** and never with admin rights. Each module later adds exactly the permissions it needs, so every permission has a reason.
2. Create an access key for it (use case "Command Line Interface").
3. Run `aws configure` with region `eu-central-1`. The key is stored in `~/.aws/credentials`, outside the repo. Never put it in a `.tf` file.
4. Check with `aws sts get-caller-identity`. This works even without permissions.

> If a key ever ends up in a commit or anywhere public, delete it in IAM right away. Rotate it from time to time, and delete it when it isn't used for a longer time.

## hosted zone

The website and the API get their own domains, so the project needs a **public Route53 hosted zone** for the root domain. It has to exist before the first `plan`: [main.tf](../main.tf) doesn't create the zone, it looks it up by name with a `data` source, and the plan fails if it isn't there.

```hcl
data "aws_route53_zone" "hosted_zone_root" {
  name = var.root_domain
}
```

- Register the domain in Route53 (that creates the hosted zone automatically), or create a public hosted zone and point the name servers of your registrar to it.
- The zone name must match `root_domain` in [variable.tf](../variable.tf).

Reading the zone needs [Route53HostedZonePolicy.json](Route53HostedZonePolicy.json). Replace `<your-hosted-zone-id>` with the zone's ID (Route53 -> Hosted zones, e.g. `Z0123456789ABCDEFGHIJ`).

| permission | on | why |
| --- | --- | --- |
| `route53:ListHostedZones` | `*` | find the zone by its name (this action has no resource-level permissions) |
| `route53:GetHostedZone`, `route53:ListTagsForResource` | the hosted zone | read the zone and its tags |

The policy only allows reading. Creating records (certificate validation, the CloudFront and API aliases) is part of the CloudFront and API Gateway modules and their policies. Like the backend policy, create it as a managed policy, so the [OIDC role](github-actions.md#oidc-role) can use it too.

## backend bucket

The state lives in S3, so my machine and GitHub Actions share one state. The bucket is created by hand and not with Terraform: the backend has to exist before Terraform can store anything in it.

### creating the bucket

```bash
# create (LocationConstraint is required outside of us-east-1)
aws s3api create-bucket \
  --bucket <your-bucket-backend-name> \
  --region eu-central-1 \
  --create-bucket-configuration LocationConstraint=eu-central-1

# versioning, to restore an older state if one breaks
aws s3api put-bucket-versioning \
  --bucket <your-bucket-backend-name> \
  --versioning-configuration Status=Enabled

# encryption with SSE-S3
aws s3api put-bucket-encryption \
  --bucket <your-bucket-backend-name> \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
```

- **Encryption:** new buckets get SSE-S3 by default anyway, but I set it explicitly so it's documented and not left to a default. SSE-S3 is free and needs no KMS permissions. On top of that, `encrypt = true` in the backend makes Terraform request encryption on every write of the state.
- **Locking:** no DynamoDB table needed. `use_lockfile = true` locks the state with a `.tflock` file in the bucket.
- **Public access:** blocked by default on new buckets.

**Who runs the commands:** the bucket only has to be created **once**. That's why I ran them in the AWS CloudShell with my main AWS user, instead of giving `terraform-local` permissions it never needs again.

The least-privilege alternative is to run them as `terraform-local` and build the policy from the errors. For the commands above it ends up as roughly this, and can be deleted afterwards:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "s3:CreateBucket",
        "s3:PutBucketVersioning",
        "s3:PutEncryptionConfiguration"
      ],
      "Resource": "arn:aws:s3:::<your-bucket-backend-name>"
    }
  ]
}
```

### connecting Terraform to the bucket

The bucket name isn't in [provider.tf](../provider.tf), so it stays out of the repo. It's passed at init:

```bash
terraform init -backend-config="bucket=<your-bucket-backend-name>"
```

GitHub Actions does the same with the `BUCKET_BACKEND` [secret](github-actions.md#secrets-and-variables).

### permissions to access the state and the lock

Policy: [BackendBucketPolicy.json](BackendBucketPolicy.json).

| permission | on | why |
| --- | --- | --- |
| `s3:ListBucket` | the bucket | check whether a state already exists |
| `s3:GetObject`, `s3:PutObject` | `/*` | read and write the state and the lock |
| `s3:DeleteObject` | `/*.tflock` | remove the lock after a run |

- `/*` is fine because the bucket only holds the state. If the bucket holds other files too, narrow it to the key, e.g. `.../terraform/backend/resume_challenge` and `.../terraform/backend/resume_challenge.tflock`. Then the policy has to change with the `key`.
- `DeleteObject` is only allowed on lock files on purpose. Terraform never deletes the state itself (even `destroy` writes an empty state), so it can't be deleted by accident.
- **Create it as a managed policy, not inline** (e.g. `terraform-backend-state`) and attach it to `terraform-local`. An inline policy can't be attached to anything else, and the [GitHub Actions OIDC role](github-actions.md#oidc-role) needs the same access.

### optional: importing the bucket into Terraform

To manage the bucket with Terraform afterwards, import it once and then remove the `import` block:

```hcl
import {
  to = aws_s3_bucket.backend
  id = "<your-bucket-backend-name>"
}

resource "aws_s3_bucket" "backend" {
  bucket = "<your-bucket-backend-name>"

  lifecycle {
    prevent_destroy = true   # otherwise terraform destroy deletes the bucket holding its own state
  }
}
```

## root configuration

| file | content |
| --- | --- |
| [provider.tf](../provider.tf) | Terraform and provider versions, the `aws` provider (`eu-central-1`), the S3 backend |
| [main.tf](../main.tf) | shared locals, the hosted zone lookup, calls the child modules |
| [variable.tf](../variable.tf) | root inputs |
| `terraform.tfvars` | local values for the inputs, not in git |

### provider.tf

- `hashicorp/aws ~> 6.0`, plus `hashicorp/archive ~> 2.0` to zip the Lambda code.
- No credentials in the file: locally they come from `aws configure`, in GitHub Actions from the OIDC role.
- Commit `.terraform.lock.hcl`, so local runs and GitHub Actions use the same provider versions.

### tags

`environment` and `managedby` in [variable.tf](../variable.tf) are only used for tagging. [main.tf](../main.tf) combines them into one map:

```hcl
locals {
  general_tags = {
    ManagedBy   = var.managedby
    Environment = var.environment
    Project     = "Terraform-Resume-Challenge"
  }
}
```

Every module gets `general_tags` as input and merges it into its resources, plus a resource-specific `Name`. The tags are optional, nothing breaks without them. It's best practice though: they show which resources belong to the project and that Terraform manages them, and costs can be filtered by tag.

#### protecting the tags

`ManagedBy` and `Project` show that a resource belongs to this project. That's why the policy of every module has a deny statement, so these two tags can't be removed:

```json
{
  "Sid": "DenyRemovingOwnershipTags",
  "Effect": "Deny",
  "Action": "dynamodb:UntagResource",
  "Resource": "*",
  "Condition": {
    "ForAnyValue:StringEquals": {
      "aws:TagKeys": ["ManagedBy", "Project"]
    }
  }
}
```

- **The condition limits the deny to these two tags.** `aws:TagKeys` are the tag names in the request, and `ForAnyValue` means at least one of them matches. Without the condition no tag could be removed at all, and in the API Gateway policy it would even block deleting the API, because both use `apigateway:DELETE`.
- **A deny wins over every allow**, also from other policies. With `"Resource": "*"` it applies to every resource of that service, not only the ones of this project.
- **To rename or remove one of the two tags**, lift the deny first. Other tags can be changed freely.
- **It only blocks removing.** The value of a tag can still be changed.
- It's optional, Terraform works without it.

### variables and terraform.tfvars

Variables without a default have to be set. Locally they go into `terraform.tfvars`, which is in the [.gitignore](../.gitignore) because of the account-specific values and secrets:

```hcl
bucket_main               = "<your-bucket-name>"
lambda_execution_role_arn = "<your-role-arn>"
root_domain               = "<your-domain>"
api_sub_domain            = "api.<your-domain>"
```

GitHub Actions sets them as `TF_VAR_<name>` environment variables from its secrets and variables instead, see [GitHub Actions](github-actions.md#secrets-and-variables). `lambda_execution_role_arn` is also `sensitive = true`, so Terraform hides it in the output.

The domains are required variables too:

| variable | value |
| --- | --- |
| `root_domain` | the name of the [hosted zone](#hosted-zone), the website runs directly on it |
| `api_sub_domain` | the domain of the API, e.g. `api.<root_domain>` |

`api_sub_domain` has to be inside `root_domain`, because its record and certificate are created in that zone.

### modules

Each service is its own child module under [modules/](../modules/), with `main.tf`, `variable.tf`, `output.tf` and a short doc. Modules never reference each other directly. Values go through the root [main.tf](../main.tf), e.g. the S3 bucket's domain as the CloudFront origin:

```hcl
main_bucket_regional_domain_name = module.s3.main_bucket_regional_domain_name
```

### running it

```bash
terraform init -backend-config="bucket=<your-bucket-backend-name>"
terraform plan
terraform apply
```

GitHub Actions runs the same steps with `-auto-approve`.
