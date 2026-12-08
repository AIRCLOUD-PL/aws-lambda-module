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

  # dynamic for_each needs an actual set, not a raw HCL tuple literal -
  # `cond ? [x] : []` evaluates to a tuple, which this Terraform version
  # rejects for a dynamic block's for_each ("Cannot use a list of ... value
  # in for_each. An iterable collection is required."); wrapping in toset()
  # produces a real set, the documented/idiomatic fix. The real map/object is
  # read straight from the variable inside `content`, not from the sentinel
  # for_each value.
  dynamic "environment" {
    for_each = toset(length(var.environment_variables) > 0 ? ["enabled"] : [])
    content {
      variables = var.environment_variables
    }
  }

  dynamic "vpc_config" {
    for_each = toset(var.vpc_config != null ? ["enabled"] : [])
    content {
      subnet_ids         = var.vpc_config.subnet_ids
      security_group_ids = var.vpc_config.security_group_ids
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
    for_each = toset(var.function_url_cors != null ? ["enabled"] : [])
    content {
      allow_credentials = var.function_url_cors.allow_credentials
      allow_headers     = var.function_url_cors.allow_headers
      allow_methods     = var.function_url_cors.allow_methods
      allow_origins     = var.function_url_cors.allow_origins
      expose_headers    = var.function_url_cors.expose_headers
      max_age           = var.function_url_cors.max_age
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
