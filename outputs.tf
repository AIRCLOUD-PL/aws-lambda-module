output "function_name" {
  description = "Name of the Lambda function."
  value       = aws_lambda_function.this.function_name
}

output "function_arn" {
  description = "ARN of the Lambda function."
  value       = aws_lambda_function.this.arn
}

output "invoke_arn" {
  description = "ARN used to invoke the function from API Gateway or other AWS service integrations (the version-qualified invoke ARN)."
  value       = aws_lambda_function.this.invoke_arn
}

output "execution_role_arn" {
  description = "ARN of the IAM execution role created for the function (trusted by lambda.amazonaws.com)."
  value       = aws_iam_role.this.arn
}

output "execution_role_name" {
  description = "Name of the IAM execution role created for the function."
  value       = aws_iam_role.this.name
}

output "function_url" {
  description = "HTTPS endpoint of the Lambda Function URL, or null when create_function_url is false."
  value       = var.create_function_url ? aws_lambda_function_url.this[0].function_url : null
}
