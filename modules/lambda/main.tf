#--------------------------------------------------------
# package the lambda function code
#---------------------------------------------------------

data "archive_file" "main" {
  type        = "zip"
  source_file = "${path.module}/src/lambda_function.py"
  output_path = "${path.module}/build/lambda_function.zip"
}

#----------------------------------
# create function
#----------------------------------

resource "aws_lambda_function" "main" {
  function_name = "${var.environment}-visitor-counter"
  role          = var.lambda_execution_role_arn
  runtime       = "python3.13"
  handler       = "lambda_function.lambda_handler"

  filename         = data.archive_file.main.output_path
  source_code_hash = data.archive_file.main.output_base64sha256

  environment {
    variables = {
      TABLE_NAME = var.dynamodb_table_name
    }
  }

  tags = merge(var.general_tags, {
    Name = "${var.environment}-visitor-counter"
  })
}

resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${aws_lambda_function.main.function_name}"
  retention_in_days = 14

  tags = merge(var.general_tags, {
    Name = "${var.environment}-lambda-Cloudwatch-logs-Group"
  })

}

#----------------------------------------
# api permission to invoke lambda
#-----------------------------------------

resource "aws_lambda_permission" "lambda_api_permission" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.main.id
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${var.api_execution_arn}/*/POST/visitors"
}

