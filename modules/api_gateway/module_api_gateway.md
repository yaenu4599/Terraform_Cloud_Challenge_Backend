# API Gateway module

The public endpoint of the visitor counter. The website calls `POST https://<api_sub_domain>/visitors`, the HTTP API forwards the request to the [Lambda](../lambda/module_lambda.md) and returns its answer.

## resources

### API

| resource | what it does |
| --- | --- |
| `aws_apigatewayv2_api.main_api_gateway` | the HTTP API, with CORS for the website |
| `aws_apigatewayv2_integration.main_api_integration` | connects the API to the Lambda (`AWS_PROXY`, payload format 2.0) |
| `aws_apigatewayv2_route.main_api_route` | the only route, `POST /visitors` |
| `aws_apigatewayv2_stage.main_api_stage` | the `$default` stage, with throttling and access logs |
| `aws_cloudwatch_log_group.api_access_logs` | the log group for the access logs, logs are kept for 14 days |

- **HTTP API instead of REST API:** cheaper, faster and enough for one route to a Lambda.
- **CORS:** only the website's origin (`https://<root_domain>`) may call the API from a browser, and only with `POST`. Any other site gets blocked by the browser.
- **`AWS_PROXY`:** the request goes to the Lambda as it is, and the Lambda's return value (status code, headers, body) is the response. No mapping in the API.
- **`$default` stage with `auto_deploy`:** every change is live right away, and the URL has no stage name in it.
- **Throttling:** 5 requests per second, bursts up to 10. More than that gets `429 Too Many Requests`. This keeps someone from driving up the count, or the bill, with a script.
- **Access logs:** one JSON line per request with the time, method, path, status and error. The Lambda's own logs only show requests that reach the function. These also show the ones the API answers itself, like `429` or a wrong path (`404`). IP addresses aren't logged.

### domain

| resource | what it does |
| --- | --- |
| `aws_apigatewayv2_domain_name.main_api_domain` | the custom domain `api_sub_domain` (regional, at least TLS 1.2) |
| `aws_apigatewayv2_api_mapping.main_api_mapping` | maps the domain to the `$default` stage |
| `aws_route53_record.main_api_record` | A record (alias) from `api_sub_domain` to the API domain |

Without a custom domain the API is only reachable on a generated URL like `abc123.execute-api.eu-central-1.amazonaws.com`, which changes when the API is recreated. The fixed domain means the website and the CSP in the [CloudFront module](../cloudfront/module_cloudfront.md#security-headers) never have to change.

### certificate

| resource | what it does |
| --- | --- |
| `aws_acm_certificate.main_api_cert` | SSL certificate for `api_sub_domain`, validated by DNS |
| `aws_route53_record.main_api_cert_record` | the DNS record ACM checks to validate the certificate |
| `aws_acm_certificate_validation.main_api_cert_validation` | waits until the certificate is issued, so the domain doesn't use it too early |

Unlike CloudFront, a regional API needs the certificate in its **own region**, so this module uses the default provider and doesn't need the `us_east_1` alias.

## inputs

| variable | from | description |
| --- | --- | --- |
| `general_tags` | root `local.general_tags` | [tags](../../additional_docs/preparation.md#tags) for every resource |
| `environment` | root `var.environment` | prefix of the API name and environment tag |
| `hosted_zone_root` | root `local.hosted_zone_root` | the ID of the [hosted zone](../../additional_docs/preparation.md#hosted-zone) for all records |
| `lambda_invoke_arn` | `module.lambda.lambda_invoke_arn` | the Lambda the integration calls |
| `allowed_origins` | root, `["https://${var.root_domain}"]` | the origins CORS allows |
| `api_sub_domain` | root `var.api_sub_domain` | the domain of the API |

## outputs

| output | used by |
| --- | --- |
| `api_execution_arn` | the Lambda module, so only this API can call the function |

## API and Lambda depend on each other

The API needs the Lambda's invoke ARN for the integration, and the Lambda needs the API's execution ARN for its permission. Like [S3 and CloudFront](../s3/module_S3.md#s3-and-cloudfront-depend-on-each-other), that's not a loop: Terraform creates the function, then the API, then the Lambda permission.

## permissions

The permissions Terraform needs for this module are in [ApiGatewayPolicy.json](ApiGatewayPolicy.json). Replace `<your-region>`, `<your-account-id>`, `<your-hosted-zone-id>` and `<your-api-name>` (`<environment>-http-api`, e.g. `dev-http-api`). Create it as a managed policy, so it can be attached to both `terraform-local` and the [OIDC role](../../additional_docs/github-actions.md#oidc-role).

API Gateway doesn't have one action per operation like other services. Its actions are mostly the HTTP methods (`GET`, `POST`, `PATCH`, `PUT`, `DELETE`), and the resource path decides what they apply to.

| statement | on | why |
| --- | --- | --- |
| `CreateHttpApi` | `/apis` | create the API |
| `ManageHttpApiAndChildren` | `/apis/*` | read, change and delete the API, its integration, route and stage |
| `TagApiChildren` | `/apis/*` | add and remove tags on the stage. AWS checks `TagResource` when the stage is created with tags |
| `CreateApiDomain` | `/domainnames` | create the custom domain |
| `ManageApiDomainAndMapping` | `/domainnames/*` | read, change and delete the domain and its API mapping |
| `ManageApiTags` | `/tags/*` | read, add and remove tags |
| `DenyRemovingOwnershipTags` | `/tags/*` and `/apis/*` (deny) | the `ManagedBy` and `Project` tags can't be removed |
| `RequestApiCertificate` | `*` | request the certificate (doesn't support a resource, the certificate doesn't exist yet) |
| `ManageApiCertificate` | certificates in your region | read, tag and delete the certificate |
| `ManageApiRecords` | the hosted zone | create and delete the validation and A records |
| `WaitForRecordChanges` | Route53 changes | wait until a record change is live |
| `ManageApiLogGroup` | the API's log group | create, set retention, tag and delete the log group |
| `SetUpAccessLogDelivery` | `*` | let API Gateway write its access logs to CloudWatch (doesn't support a resource) |
| `DenyRemovingCertificateAndLogTags` | `*` (deny) | the same protection for certificates and log groups |

- **Needs the [hosted zone policy](../../additional_docs/Route53HostedZonePolicy.json) too**, for reading the zone.
- **The API ID isn't known before the API exists**, so the statements allow every API and domain in the region (`/apis/*`, `/domainnames/*`), not one specific ID.
- **`DenyRemovingOwnershipTags`** only blocks these two tag keys, like in the [DynamoDB policy](../dynamodb/module_dynamodb.md#permissions). A deny wins over every allow: to rename one of them, lift the deny first. More in [protecting the tags](../../additional_docs/preparation.md#protecting-the-tags).
