# Terraform Cloud Resume Challenge: Backend

The infrastructure for my resume website on AWS, built completely with Terraform. It includes a visitor counter, automated tests and a GitHub Actions pipeline. This is my version of the [Cloud Resume Challenge](https://cloudresumechallenge.dev/).

The website files (HTML, CSS, JavaScript) are not part of this repository. They get their own frontend repository.

## Architecture

```mermaid
flowchart LR
    visitor([Visitor])

    subgraph website [Website]
        cloudfront[CloudFront] --> s3[(S3 bucket)]
    end

    subgraph counter [Visitor counter]
        api[API Gateway] --> lambda[Lambda] --> dynamodb[(DynamoDB)]
    end

    visitor -- "loads the page" --> cloudfront
    visitor -- "POST /visitors" --> api
```

- **Website:** CloudFront serves the files from a private S3 bucket over HTTPS.
- **Visitor counter:** the website calls the API on every visit. The Lambda function increases the count in DynamoDB and returns the new number.
- **Domains:** Route 53 and ACM provide the DNS records and certificates for the website and the API.

## About me and this project

Hey, I'm Yannik. I'm currently an IT specialist, mostly doing support work. After some amazing travel experiences in Asia, I really wanted to move towards remote work. My current job depends heavily on in-person support, so that wasn't really possible. That's when I started learning AWS.

I first did the AWS Solutions Architect certification and then CloudOps. I knew how things work in AWS, but I didn't have much hands-on experience. I started with a few Terraform modules, but I wanted to do a real project, so I took on the resume challenge.

First I researched what I had to do and built everything by hand in the AWS console:

1. **The website:** I wanted to write my own HTML page, but quickly noticed it would take too long. So I had AI make a basic one.
2. **Hosting:** I created a bucket, bought the domain, and set up a CloudFront distribution with a DNS record. And boom, I had my first ever website!
3. **The visitor counter:** I created the DynamoDB table, an HTTP API and a Python Lambda function. That took a while, but after the fifth try or so, everything worked.

That was the easy part. Then I had to put everything into Terraform and make it work there too. This repository is the result, and the documentation explains each step and the reason behind it.

## Documentation

Start with the preparation, then go through the modules in the order I built them.

| step | what it covers |
| --- | --- |
| [Preparation](additional_docs/preparation.md) | tools, credentials, hosted zone, remote state and root configuration |
| [S3](modules/s3/module_S3.md) | the private bucket for the website files |
| [CloudFront](modules/cloudfront/module_cloudfront.md) | HTTPS, caching, security headers and the domain of the website |
| [DynamoDB](modules/dynamodb/module_dynamodb.md) | the table with the visitor count |
| [API Gateway](modules/api_gateway/module_api_gateway.md) | the public endpoint of the visitor counter |
| [Lambda](modules/lambda/module_lambda.md) | the Python function and its tests |
| [GitHub Actions](additional_docs/github-actions.md) | the pipeline and its access to AWS with OIDC, without stored access keys |

Every module also has a least-privilege IAM policy with exactly the permissions Terraform needs for it.

## Deploying it yourself

1. Follow the [preparation](additional_docs/preparation.md): it sets up the credentials, the hosted zone, the state bucket and `terraform.tfvars`.
2. Create the IAM policies from the module docs and the [Lambda execution role](modules/lambda/module_lambda.md#execution-role).
3. Run Terraform:

```bash
terraform init -backend-config="bucket=<your-bucket-backend-name>"
terraform plan
terraform apply
```

## What I took from it

This project took me really long because I procrastinated so much. Now I'm trying to build better habits, and finishing this project and its documentation is the first stepping stone. The goal is still the same: working remotely and traveling the world.
