output "lambda_invoke_arn" {
  description = "invoke arn used by the api gateway integration"
  value       = aws_lambda_function.main.invoke_arn
}
