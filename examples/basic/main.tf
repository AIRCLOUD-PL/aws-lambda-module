terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = "eu-west-1"
}

# Zip the committed placeholder source at plan time rather than committing a
# binary .zip (this catalog's .gitignore excludes *.zip on purpose). The
# archive provider needs no credentials and this data source is not read
# during a bare `terraform validate`, so no real build step is required for
# this example to validate.
data "archive_file" "lambda" {
  type        = "zip"
  source_file = "${path.module}/src/index.js"
  output_path = "${path.module}/lambda.zip"
}

module "this" {
  source = "../../"

  function_name    = "basic-function"
  handler          = "index.handler"
  runtime          = "nodejs22.x"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256

  environment_variables = {
    LOG_LEVEL = "info"
  }
}
