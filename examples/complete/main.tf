terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "eu-west-1"
}

module "this" {
  source = "../../"

  function_name = "complete-function"
  description   = "Container-image Lambda with a VPC attachment and a public Function URL"

  package_type = "Image"
  image_uri    = "123456789012.dkr.ecr.eu-west-1.amazonaws.com/complete-function:1.0.0"

  architectures = ["arm64"]
  memory_size   = 512
  timeout       = 30

  environment_variables = {
    LOG_LEVEL = "info"
    APP_ENV   = "production"
  }

  vpc_config = {
    subnet_ids         = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
    security_group_ids = ["sg-0123456789abcdef0"]
  }

  additional_policy_arns = [
    "arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess",
  ]

  create_function_url    = true
  function_url_auth_type = "AWS_IAM"

  function_url_cors = {
    allow_origins = ["https://example.com"]
    allow_methods = ["GET", "POST"]
  }

  tags = {
    environment = "production"
    team        = "platform"
  }
}
