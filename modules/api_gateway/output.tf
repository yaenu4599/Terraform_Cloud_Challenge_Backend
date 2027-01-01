output "api_execution_arn" {
  description = "api execution arn for the lambda permission"
  value       = aws_apigatewayv2_api.main_api_gateway.execution_arn
}