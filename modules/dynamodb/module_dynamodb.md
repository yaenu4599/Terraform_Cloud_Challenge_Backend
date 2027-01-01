# DynamoDB module

The table that stores the visitor count of the website. The [Lambda](../lambda/module_lambda.md) increases it by one on every visit and returns the new value, which the website shows.

## resources

| resource | what it does |
| --- | --- |
| `aws_dynamodb_table.main` | the table `<environment>-WebsiteVisitors` |

- **One item for the whole count.** The partition key is `visitors` (string). The Lambda only ever uses the item `visitors = "count"` and keeps the number in the attribute `ViewerCount`. DynamoDB is schemaless, so `ViewerCount` doesn't have to be declared in Terraform: only key attributes are.
- **The item isn't created by Terraform.** The Lambda uses `ADD`, which creates the item on the first visit and increases it on every visit after that. `ADD` is atomic, so parallel visitors don't overwrite each other's count.
- **`PAY_PER_REQUEST`:** no capacity to plan, and it's paid per read and write. With the traffic of a resume website, that stays within the free tier or costs cents.
- **The environment is part of the name**, so a `dev` and a `prod` table can live in the same account.

## inputs

| variable | from | description |
| --- | --- | --- |
| `general_tags` | root `local.general_tags` | [tags](../../additional_docs/preparation.md#tags) for every resource |
| `environment` | root `var.environment` | prefix of the table name and environment tag |

## outputs

| output | used by |
| --- | --- |
| `dynamodb_table_name` | the Lambda module, as the environment variable `TABLE_NAME` |
| `dynamodb_table_arn` | currently not used outside the module (the Lambda execution role is created by hand) |

## permissions

The permissions Terraform needs for this module are in [DynamodbPolicy.json](DynamodbPolicy.json). Replace `<your-region>`, `<your-account-id>` and `<your-table-name>` (e.g. `dev-WebsiteVisitors`). Create it as a managed policy, so it can be attached to both `terraform-local` and the [OIDC role](../../additional_docs/github-actions.md#oidc-role).

| statement | on | why |
| --- | --- | --- |
| `ManageVisitorTable` | the table | create, update, tag and delete the table |
| `ReadVisitorTableSettings` | the table | read the table's settings on every `plan` |
| `DenyRemovingOwnershipTags` | `*` (deny) | the `ManagedBy` and `Project` tags can't be removed from any table |

- **Terraform only manages the table, it never reads or writes items.** The counting permissions (`dynamodb:UpdateItem`) belong to the Lambda execution role, not to this policy.
- **`ReadVisitorTableSettings`** includes backups and TTL, because the AWS provider reads them when it refreshes the table, even though the module doesn't set them.
- **`DenyRemovingOwnershipTags`** only blocks these two tag keys, so other tags can still be changed. A deny wins over every allow, also from other policies: to rename one of these two tags, the deny has to be lifted first. More in [protecting the tags](../../additional_docs/preparation.md#protecting-the-tags).
- With one table per environment, `<your-table-name>` can also be a pattern like `*-WebsiteVisitors`.
