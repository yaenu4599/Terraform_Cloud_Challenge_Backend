# GitHub Actions

The pipeline in [.github/workflows/github-actions.yml](../.github/workflows/github-actions.yml) tests the Lambda code and runs Terraform. It logs in to AWS with OIDC, so there are no AWS access keys stored in GitHub.

- [what the workflow does](#what-the-workflow-does)
- [OIDC role](#oidc-role)
- [secrets and variables](#secrets-and-variables)

## what the workflow does

| trigger | what runs |
| --- | --- |
| push to `main` or `dev` | Lambda tests, then `terraform plan` |
| manual run (Actions -> the workflow -> "Run workflow") | Lambda tests, then `Plan`, `Apply` or `Destroy`, whichever is selected |

- The `Terraform` job only starts if the `test` job (pytest on [modules/lambda/tests](../modules/lambda/tests)) passes.
- A push never changes anything in AWS. `apply` and `destroy` only run manually and use `-auto-approve`, since nobody can type `yes` in a pipeline.
- Terraform is pinned to `~1.17.0`, so the pipeline doesn't jump to a new minor version. It has to allow the same versions as `required_version` in [provider.tf](../provider.tf). The syntax is different there: `~> 1.17.0`.
- The workflow needs `id-token: write` to request the OIDC token from GitHub.

## OIDC role

Instead of an access key, GitHub gets a short-lived token for every run and exchanges it for temporary credentials of an IAM role. Nothing can leak that works for longer than one run.

### 1. identity provider

Once per AWS account: IAM -> Identity providers -> Add provider -> OpenID Connect

| field | value |
| --- | --- |
| provider URL | `https://token.actions.githubusercontent.com` |
| audience | `sts.amazonaws.com` |

### 2. role and trust policy

IAM -> Roles -> Create role -> Web identity -> the provider from step 1. Then replace the trust policy with [GitHubOIDCTrustPolicy.json](GitHubOIDCTrustPolicy.json) and fill in the placeholders.

The trust policy decides **who** can use the role:

- `aud` must be `sts.amazonaws.com`, so only tokens meant for AWS are accepted.
- `sub` only allows the `main` and `dev` branches of this one repository. A run from any other branch or repository, including a manual run started on another branch, can't assume the role.

#### filling in the repository

In the repository on GitHub, go to **Settings -> Actions -> OIDC**. It shows the start of the `sub` for this repository. Copy it into both `sub` lines of the trust policy and keep the branch at the end:

```text
repo:<github-user>@<github-user-id>/<repo-name>@<repo-id>:ref:refs/heads/main
```

- Repositories created before July 15, 2026 can have the older format without the IDs. Use whatever the settings page shows.
- `<your-account-id>` is in the menu at the top right of the AWS console.
- If the `sub` doesn't match exactly, the login fails with `Not authorized to perform sts:AssumeRoleWithWebIdentity`. This also happens after renaming the repository, so update the trust policy then.

### 3. permissions

The permissions decide **what** the role can do. Attach the same managed policies as `terraform-local` (that's why they're managed and not inline, see [preparation](preparation.md)):

- `terraform-backend-state` ([BackendBucketPolicy.json](BackendBucketPolicy.json))
- the hosted zone policy ([Route53HostedZonePolicy.json](Route53HostedZonePolicy.json))
- the policies of the modules, described in each module's doc

## secrets and variables

`terraform.tfvars` isn't in the repo, so the pipeline gets its values from the repository settings instead. GitHub has two kinds:

| | secret | variable |
| --- | --- | --- |
| readable after saving | no, only overwritable | yes |
| in the logs | masked as `***` | shown in plain text |
| in the workflow | `${{ secrets.NAME }}` | `${{ vars.NAME }}` |
| use for | anything that reveals the account or could be misused | plain configuration that is public anyway |

### adding them

In the repository on GitHub: **Settings -> Secrets and variables -> Actions**. Add each secret in the tab "Secrets" and each variable in the tab "Variables" with "New repository secret" / "New repository variable". The name has to match the workflow exactly.

### what goes where

**Secrets**

| name | value | used for |
| --- | --- | --- |
| `AWS_ACCOUNT_ID` | the 12-digit account ID | building the role ARN |
| `AWS_OIDC_ROLE` | the role **name** (not the ARN) | building the role ARN |
| `BUCKET_BACKEND` | name of the [backend bucket](preparation.md#backend-bucket) | `terraform init -backend-config` |
| `LAMBDA_EXECUTION_ROLE_ARN` | ARN of the Lambda execution role | `TF_VAR_lambda_execution_role_arn` |

These reveal the account, its roles or where the state lives, so they stay hidden.

**Variables**

| name | value | used for |
| --- | --- | --- |
| `BUCKET_MAIN` | name of the website bucket | `TF_VAR_bucket_main` |
| `ROOT_DOMAIN` | the domain of the website and the hosted zone | `TF_VAR_root_domain` |
| `API_SUB_DOMAIN` | the domain of the API | `TF_VAR_api_sub_domain` |

The domains are public anyway, and the website bucket name isn't sensitive: the bucket is private and only reachable through CloudFront. As variables they stay readable, which makes debugging easier.

Terraform reads every `TF_VAR_<name>` environment variable as the variable `<name>`. That's how the workflow passes these values into Terraform.
