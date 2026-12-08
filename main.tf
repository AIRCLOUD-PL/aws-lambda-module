# AWS Lambda Module
#
# Creates a single Lambda function plus the execution role Lambda requires
# but does not provide automatically (same pattern as aws-eks-module's
# cluster/node-group roles): a role trusted by lambda.amazonaws.com, with
# AWSLambdaBasicExecutionRole attached by default (CloudWatch Logs write
# access) and AWSLambdaVPCAccessExecutionRole attached only when var.vpc_config
# is set (ENI management permissions, which Lambda needs for VPC attachment
# but which are pointless - and an unnecessary privilege - outside a VPC).
#
# Trigger design decision: this module exposes an optional Lambda Function
# URL (aws_lambda_function_url) rather than wiring up API Gateway, EventBridge,
# or another trigger integration. A Function URL is a single, Lambda-native
# resource that needs no additional routing infrastructure, which keeps this
# module generic and composable - callers who need API Gateway, ALB, SQS,
# S3, or EventBridge triggers can grant those services invoke permission
# against this module's `function_arn` output via their own
# `aws_lambda_permission` / `aws_lambda_event_source_mapping` resources,
# without this module having to special-case every trigger type.
#
# Secrets design decision: unlike GCP Cloud Run, which can reference Secret
# Manager directly from the resource (see gcp-cloud-run-module), the AWS
# Lambda resource has no equivalent "reference a secret, don't embed it"
# mechanism - `environment.variables` only accepts literal values, encrypted
# at rest with the account's default KMS key (or var.kms_key_arn). Since any
# entry in this map could be a secret and Lambda offers no way to tell plain
# config apart from secret values at the resource level, the entire
# `environment_variables` variable is marked `sensitive = true` to keep
# secret-looking values out of plan/apply console output.

data "aws_iam_policy_document" "assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${var.function_name}-execution-role"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "basic_execution" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "vpc_access" {
  count = var.vpc_config != null ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "additional" {
  for_each = toset(var.additional_policy_arns)

  role       = aws_iam_role.this.name
  policy_arn = each.value
}

resource "aws_lambda_function" "this" {
  function_name = var.function_name
  description   = var.description
  role          = aws_iam_role.this.arn
  package_type  = var.package_type

  # Zip-only attributes - null (omitted) entirely for package_type = "Image",
  # which AWS rejects if handler/runtime/filename are set.
  filename         = var.package_type == "Zip" ? var.filename : null
  source_code_hash = var.package_type == "Zip" ? coalesce(var.source_code_hash, var.filename != null ? filebase64sha256(var.filename) : null) : null
  handler          = var.package_type == "Zip" ? var.handler : null
  runtime          = var.package_type == "Zip" ? var.runtime : null

  # Image-only attribute.
  image_uri = var.package_type == "Image" ? var.image_uri : null

  architectures                  = var.architectures
  memory_size                    = var.memory_size
  timeout                        = var.timeout
  reserved_concurrent_executions = var.reserved_concurrent_executions
  kms_key_arn                    = var.kms_key_arn

  tags = var.tags

  dynamic "environment" {
    for_each = length(var.environment_variables) > 0 ? [var.environment_variables] : []
    content {
      variables = environment.value
    }
  }

  dynamic "vpc_config" {
    for_each = var.vpc_config != null ? [var.vpc_config] : []
    content {
      subnet_ids         = vpc_config.value.subnet_ids
      security_group_ids = vpc_config.value.security_group_ids
    }
  }

  # Lambda validates the execution role's attached policies at
  # function-creation time; the implicit dependency via `role` is not always
  # sufficient (same caveat as EKS's cluster/node-group role attachments).
  depends_on = [
    aws_iam_role_policy_attachment.basic_execution,
    aws_iam_role_policy_attachment.vpc_access,
    aws_iam_role_policy_attachment.additional,
  ]

  lifecycle {
    precondition {
      condition     = var.package_type != "Zip" || (var.filename != null && var.handler != null && var.runtime != null)
      error_message = "When package_type is \"Zip\", filename, handler, and runtime are all required."
    }
    precondition {
      condition     = var.package_type != "Image" || var.image_uri != null
      error_message = "When package_type is \"Image\", image_uri is required."
    }
  }
}

resource "aws_lambda_function_url" "this" {
  count = var.create_function_url ? 1 : 0

  function_name      = aws_lambda_function.this.function_name
  authorization_type = var.function_url_auth_type

  dynamic "cors" {
    for_each = var.function_url_cors != null ? [var.function_url_cors] : []
    content {
      allow_credentials = cors.value.allow_credentials
      allow_headers     = cors.value.allow_headers
      allow_methods     = cors.value.allow_methods
      allow_origins     = cors.value.allow_origins
      expose_headers    = cors.value.expose_headers
      max_age           = cors.value.max_age
    }
  }
}

# A public ("NONE" auth type) Function URL additionally requires an explicit
# resource-based policy statement granting invoke access - AWS does not infer
# this from authorization_type alone. AWS_IAM (the default) needs no such
# statement: callers authenticate with SigV4 and must already hold
# lambda:InvokeFunctionUrl via their own IAM policy.
resource "aws_lambda_permission" "function_url_public" {
  count = var.create_function_url && var.function_url_auth_type == "NONE" ? 1 : 0

  statement_id           = "AllowPublicFunctionUrlInvoke"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.this.function_name
  principal              = "*"
  function_url_auth_type = "NONE"
}
