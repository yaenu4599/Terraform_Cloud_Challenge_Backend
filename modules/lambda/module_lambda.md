# Lambda module

The visitor counter. The [API Gateway](../api_gateway/module_api_gateway.md) calls the function on every visit, the function increases the count in the [DynamoDB table](../dynamodb/module_dynamodb.md) by one and returns the new value as JSON:

```json
{"ViewerCount": 42}
```

## resources

| resource | what it does |
| --- | --- |
| `data.archive_file.main` | zips [src/lambda_function.py](src/lambda_function.py) into `build/lambda_function.zip` |
| `aws_lambda_function.main` | the function `<environment>-visitor-counter` (Python 3.13) |
| `aws_cloudwatch_log_group.lambda` | the function's log group, logs are kept for 14 days |
| `aws_lambda_permission.lambda_api_permission` | lets only this API call the function, only on `POST /visitors` |

- **Packaging:** the `archive` provider builds the zip on every `plan`. `source_code_hash` changes when the code changes, so Terraform only uploads a new version when there's something new. The `build/` folder is in the [.gitignore](../../.gitignore). No dependencies are packaged: the Lambda runtime already includes `boto3`.
- **Table name:** comes in as the environment variable `TABLE_NAME`, so the code has no hardcoded table.
- **Log group:** Lambda creates one by itself on the first run, but then without retention, so logs are kept forever. Creating it in Terraform sets 14 days and deletes the logs with `destroy`.
- **Execution role:** the role the function runs with is created by hand and passed in as `lambda_execution_role_arn` (see [execution role](#execution-role)).

## the code

[src/lambda_function.py](src/lambda_function.py) does one `update_item` with `ADD ViewerCount :inc`:

- `ADD` creates the item on the first visit and increases it on every visit after that, so the table doesn't need to be filled first.
- It's atomic, so parallel visitors don't overwrite each other's count.
- `ReturnValues="UPDATED_NEW"` returns the new count in the same call, no second read needed.

The DynamoDB client is created outside the handler, so warm invocations reuse the connection.

## tests

[tests/test_lambda_function.py](tests/test_lambda_function.py) tests the handler with [moto](https://github.com/getmoto/moto), which fakes DynamoDB locally. No AWS account is needed, and fake credentials make sure the tests can't reach a real one.

```bash
pip install -r modules/lambda/requirements-dev.txt
pytest modules/lambda/tests -v
```

GitHub Actions runs the same tests before every Terraform run. If they fail, Terraform doesn't start.

## inputs

| variable | from | description |
| --- | --- | --- |
| `general_tags` | root `local.general_tags` | [tags](../../additional_docs/preparation.md#tags) for every resource |
| `environment` | root `var.environment` | prefix of the function name and environment tag |
| `dynamodb_table_name` | `module.dynamodb.dynamodb_table_name` | the table the function writes to |
| `lambda_execution_role_arn` | root `var.lambda_execution_role_arn` | the hand-made execution role |
| `api_execution_arn` | `module.http_api_gateway.api_execution_arn` | the API allowed to call the function |

## outputs

| output | used by |
| --- | --- |
| `lambda_invoke_arn` | the API Gateway module, for the integration |

## execution role

The role the function runs with. It's created by hand, with:

- a trust policy for `lambda.amazonaws.com`, so Lambda can assume it
- [LambdaBasicExecutionPolicy.json](LambdaBasicExecutionPolicy.json) as its permissions

| statement | on | why |
| --- | --- | --- |
| `IncrementVisitorCount` | the table | `UpdateItem` is the only call the code makes |
| `WriteOwnLogs` | the function's log group | write log streams and events |

`logs:CreateLogGroup` isn't needed, because Terraform creates the log group.

## permissions

The permissions Terraform needs for this module are in [LambdaPolicy.json](LambdaPolicy.json). Replace `<your-region>`, `<your-account-id>`, `<your-function-name>` (e.g. `dev-visitor-counter`) and `<your-execution-role-name>`. Create it as a managed policy, so it can be attached to both `terraform-local` and the [OIDC role](../../additional_docs/github-actions.md#oidc-role).

| statement | on | why |
| --- | --- | --- |
| `ManageVisitorCounterFunction` | the function | create, update, tag and delete the function, add and remove the API permission |
| `ReadVisitorCounterFunctionSettings` | the function | read the function's settings on every `plan` |
| `PassOnlyTheExecutionRole` | the execution role | hand the role to Lambda, only this role and only to Lambda |
| `ListLogGroups` | `*` | list log groups (doesn't support a resource) |
| `ManageFunctionLogGroup` | the function's log group | create, set retention, tag and delete the log group |
| `DenyRemovingOwnershipTags` | `*` (deny) | the `ManagedBy` and `Project` tags can't be removed from functions and log groups, see [protecting the tags](../../additional_docs/preparation.md#protecting-the-tags) |

- **`iam:PassRole`** is what stops this policy from being a way to more rights: without the resource and the `iam:PassedToService` condition, Terraform could give the function any role in the account.
- With one function per environment, `<your-function-name>` can also be a pattern like `*-visitor-counter`.
