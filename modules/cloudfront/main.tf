#------------------------------
# preparation
#------------------------------

# alias for certification
terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "~> 6.0"
      configuration_aliases = [aws.us_east_1]
    }
  }
}

# local tag, so i can easily change it. Only 2 resources use it
locals {
  s3_origin_id = "s3-origin"

  # id of the aws managed policy "CachingOptimized", it is the same in every aws account
  caching_optimized_policy_id = "658327ea-f89d-4fab-a63d-7e88639e58f6"
}

#-------------------------------------------
# cloudfront distribution 
#--------------------------------------------

resource "aws_cloudfront_distribution" "s3_distribution" {
  origin {
    domain_name              = var.main_bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.default.id
    origin_id                = local.s3_origin_id
  }

  enabled             = true
  is_ipv6_enabled     = true
  comment             = "distribution for a static website"
  default_root_object = "index.html"

  aliases = [var.root_domain]

  default_cache_behavior {
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    target_origin_id           = local.s3_origin_id
    viewer_protocol_policy     = "redirect-to-https"
    compress                   = true
    cache_policy_id            = local.caching_optimized_policy_id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.Cloudfront_header_policy.id
  }

  price_class = "PriceClass_100"

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.cloudfront_cert_validation.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = merge(var.general_tags, {
    Name = "s3-distribution-${var.root_domain}"
  })
}

resource "aws_cloudfront_origin_access_control" "default" {
  name                              = "oac-${var.root_domain}"
  description                       = "s3 oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

#-------------------------------------------
# security headers
#--------------------------------------------

resource "aws_cloudfront_response_headers_policy" "Cloudfront_header_policy" {
  name    = "Cloudfront_security_headers_policy"
  comment = "Security headers for a cloudfront distribution"

  security_headers_config {
    strict_transport_security {
      access_control_max_age_sec = 63072000
      include_subdomains         = true
      preload                    = true
      override                   = true
    }

    content_type_options {
      override = true
    }

    frame_options {
      frame_option = "DENY"
      override     = true
    }

    xss_protection {
      protection = false
      override   = true
    }

    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }

    content_security_policy {
      content_security_policy = join("; ", [
        "default-src 'none'",
        "script-src 'self'",
        "style-src 'self'",
        "img-src 'self'",
        "font-src 'self'",
        "connect-src https://${var.api_sub_domain}",
        "frame-ancestors 'none'",
        "base-uri 'none'",
        "form-action 'none'",
        "upgrade-insecure-requests"
      ])
      override = true
    }
  }

  custom_headers_config {
    items {
      header   = "Permissions-Policy"
      value    = "camera=(), microphone=(), geolocation=(), payment=(), usb=()"
      override = true
    }
  }
}

#--------------------------
# certification
#--------------------------

resource "aws_acm_certificate" "cloudfront_cert" {
  provider          = aws.us_east_1
  domain_name       = var.root_domain
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(var.general_tags, {
    Name = "cert-cloudfront-${var.root_domain}"
  })
}

resource "aws_route53_record" "cloudfront_cert_record" {
  for_each = {
    for dvo in aws_acm_certificate.cloudfront_cert.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  allow_overwrite = true
  name            = each.value.name
  records         = [each.value.record]
  ttl             = 60
  type            = each.value.type
  zone_id         = var.hosted_zone_root
}

resource "aws_acm_certificate_validation" "cloudfront_cert_validation" {
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.cloudfront_cert.arn
  validation_record_fqdns = [for r in aws_route53_record.cloudfront_cert_record : r.fqdn]
}

#---------------------
# domain 
#----------------------

resource "aws_route53_record" "cloudfront" {
  zone_id = var.hosted_zone_root
  name    = var.root_domain
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.s3_distribution.domain_name
    zone_id                = aws_cloudfront_distribution.s3_distribution.hosted_zone_id
    evaluate_target_health = false
  }
}

# same as the A record, but for visitors with ipv6
resource "aws_route53_record" "cloudfront_ipv6" {
  zone_id = var.hosted_zone_root
  name    = var.root_domain
  type    = "AAAA"

  alias {
    name                   = aws_cloudfront_distribution.s3_distribution.domain_name
    zone_id                = aws_cloudfront_distribution.s3_distribution.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "caa" {
  zone_id = var.hosted_zone_root
  name    = var.root_domain
  type    = "CAA"
  ttl     = 3600
  records = ["0 issue \"amazon.com\""]
}

#-------------------------------------------
# ssm parameter store
#--------------------------------------------

resource "aws_ssm_parameter" "cloudfront_id" {
  name  = "/resume/cloudfront_id"
  type  = "String"
  value = aws_cloudfront_distribution.s3_distribution.id

  tags = merge(var.general_tags, {
    Name = "cloudfront-distribution-id"
  })
}

