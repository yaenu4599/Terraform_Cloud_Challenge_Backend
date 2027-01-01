# CloudFront module

Serves the website from the private [S3 bucket](../s3/module_S3.md) over HTTPS on the root domain. CloudFront is the only way in: it reads the bucket with Origin Access Control (OAC), caches the files at the edge and adds security headers to every response.

## resources

### distribution

| resource | what it does |
| --- | --- |
| `aws_cloudfront_distribution.s3_distribution` | the distribution, with the bucket as its only origin |
| `aws_cloudfront_origin_access_control.default` | OAC, CloudFront signs every request to the bucket (SigV4) |
| `aws_cloudfront_response_headers_policy.Cloudfront_header_policy` | security headers on every response |

Settings of the distribution:

- **alias** `root_domain`, with the certificate from [certificate](#certificate) (SNI, at least TLS 1.2).
- **`default_root_object`** `index.html`, so the root domain shows the website.
- **HTTP is redirected to HTTPS.** Only `GET` and `HEAD` are allowed, since the site is static.
- **Cache:** the AWS managed policy `CachingOptimized`: 1 day by default, at most 1 year. Query strings and cookies aren't part of the cache key and aren't forwarded, so every visitor gets the same cached file. After uploading new website files, the cache needs an invalidation, otherwise visitors can see the old version for up to a day.
- **Compression:** `compress = true` sends text files like HTML, CSS and JS compressed (Gzip or Brotli), so they load faster.
- **`PriceClass_100`:** only edge locations in North America and Europe. This is the cheapest class, and most visitors are expected there.
- **No geo restriction.**

### security headers

| header | value | why |
| --- | --- | --- |
| `Strict-Transport-Security` | 2 years, with subdomains and preload | browsers only use HTTPS for the domain |
| `X-Content-Type-Options` | `nosniff` | browsers don't guess file types |
| `X-Frame-Options` | `DENY` | the site can't be embedded in a frame (clickjacking) |
| `X-XSS-Protection` | `0` | turns off the old XSS filter of browsers, which can cause more problems than it solves. The CSP replaces it. |
| `Referrer-Policy` | `strict-origin-when-cross-origin` | other sites only see the domain, not the full URL |
| `Content-Security-Policy` | only own files, API calls only to the API domain | blocks injected scripts and calls to foreign servers |
| `Permissions-Policy` | camera, microphone, geolocation, payment, USB off | the site can't ask for any of these |

All of them use `override = true`, so they replace whatever the origin sends.

### certificate

| resource | what it does |
| --- | --- |
| `aws_acm_certificate.cloudfront_cert` | SSL certificate for `root_domain`, validated by DNS |
| `aws_route53_record.cloudfront_cert_record` | the DNS record ACM checks to validate the certificate |
| `aws_acm_certificate_validation.cloudfront_cert_validation` | waits until the certificate is issued, so the distribution doesn't use it too early |

The certificate and its validation use the `us_east_1` provider, see [second provider for us-east-1](#second-provider-for-us-east-1).

`create_before_destroy` on the certificate means a new certificate is issued before the old one is deleted, so the distribution never ends up without one.

### DNS

| resource | what it does |
| --- | --- |
| `aws_route53_record.cloudfront` | A record (alias) from `root_domain` to the distribution, for IPv4 |
| `aws_route53_record.cloudfront_ipv6` | AAAA record (alias), the same for IPv6 |
| `aws_route53_record.caa` | CAA record, only Amazon may issue certificates for the domain |

### SSM parameter

| resource | what it does |
| --- | --- |
| `aws_ssm_parameter.cloudfront_id` | stores the distribution ID under `/resume/cloudfront_id` |

The frontend repository reads it, so it doesn't need the ID hardcoded.

## inputs

| variable | from | description |
| --- | --- | --- |
| `general_tags` | root `local.general_tags` | [tags](../../additional_docs/preparation.md#tags) for every resource |
| `hosted_zone_root` | root `local.hosted_zone_root` | the ID of the [hosted zone](../../additional_docs/preparation.md#hosted-zone) for all records |
| `main_bucket_regional_domain_name` | `module.s3.main_bucket_regional_domain_name` | the bucket as the origin |
| `root_domain` | root `var.root_domain` | the domain of the website |
| `api_sub_domain` | root `var.api_sub_domain` | the domain of the API, allowed in the [Content-Security-Policy](#security-headers) |

## outputs

| output | used by |
| --- | --- |
| `cloudfront_arn` | the S3 module, so only this distribution can read the bucket |

## second provider for us-east-1

CloudFront only accepts certificates from `us-east-1`, while everything else runs in `eu-central-1`. That's why the module needs a second AWS provider for that region:

```hcl
terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "~> 6.0"
      configuration_aliases = [aws.us_east_1]   # the module expects a provider called aws.us_east_1
    }
  }
}
```

The root module defines it in [provider.tf](../../provider.tf) and passes it in:

```hcl
# provider.tf
provider "aws" {
  region = "us-east-1"
  alias  = "us_east_1"
}

# main.tf
module "cloudfront" {
  # ...
  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }
}
```

Only the certificate and its validation use it (`provider = aws.us_east_1`). Everything else uses the default provider.

## permissions

The permissions Terraform needs for this module are in [CloudfrontPolicy.json](CloudfrontPolicy.json). Replace the placeholders: `<your-account-id>`, `<your-hosted-zone-id>`, `<your-region>` (where the parameter lives, e.g. `eu-central-1`) and `<your-parameter-name>` (the name without the leading `/`, e.g. `resume/cloudfront_id`). Create it as a managed policy, so it can be attached to both `terraform-local` and the [OIDC role](../../additional_docs/github-actions.md#oidc-role).

| statement | on | why |
| --- | --- | --- |
| `ManageWebsiteDistribution` | distributions | create, read, update, delete and tag the distribution |
| `ManageOriginAccessControl` | OACs | create, read, update and delete the OAC |
| `ManageSecurityHeadersPolicy` | response headers policies | create, read, update and delete the security headers |
| `RequestWebsiteCertificate` | `*` | request the certificate (doesn't support a resource, the certificate doesn't exist yet) |
| `ManageWebsiteCertificate` | certificates in `us-east-1` | read, tag and delete the certificate |
| `ManageWebsiteRecords` | the hosted zone | create and delete the validation, A, AAAA and CAA records |
| `WaitForRecordChanges` | Route53 changes | wait until a record change is live |
| `ListParameters` | `*` | list SSM parameters (doesn't support a resource) |
| `ManageDistributionIdParameter` | the parameter | create, read, tag and delete the parameter |
| `DenyRemovingOwnershipTags` | `*` (deny) | the `ManagedBy` and `Project` tags can't be removed from distributions, certificates and parameters |

- **Needs the [hosted zone policy](../../additional_docs/Route53HostedZonePolicy.json) too.** Reading the zone (`ListHostedZones`, `GetHostedZone`, `ListTagsForResource`) is already in there, so it isn't repeated here.
- **The IDs aren't known before the resources exist**, so the CloudFront and ACM statements allow every resource of that type in the account (`distribution/*`, `certificate/*`, ...), not one specific ID.
- **Tags:** the statements can add and remove tags, because Terraform removes the old tag when a tag is renamed or deleted in the code. Only `ManagedBy` and `Project` can't be removed, see [protecting the tags](../../additional_docs/preparation.md#protecting-the-tags).
