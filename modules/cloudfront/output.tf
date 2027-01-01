output "cloudfront_arn" {
  description = "arn of the cloudfront distribution, used for the origin policy in the s3 module"
  value       = aws_cloudfront_distribution.s3_distribution.arn
}