variable "function_name" {
  description = "Name of the Lambda function. Also used as a prefix for the IAM execution role this module creates."
  type        = string
}

variable "description" {
  description = "Description of the Lambda function."
  type        = string
  default     = null
}

variable "package_type" {
  description = "Deployment package type: \"Zip\" (filename + handler + runtime) or \"Image\" (image_uri, a container image in ECR). Defaults to \"Zip\"."
  type        = string
  default     = "Zip"

  validation {
    condition     = contains(["Zip", "Image"], var.package_type)
    error_message = "package_type must be either \"Zip\" or \"Image\"."
  }
}

variable "filename" {
  description = "Path to the local deployment package (.zip). Required when package_type is \"Zip\". This module does not upload to S3 or build the archive - point this at a zip your build/CI step already produced (e.g. via an `archive_file` data source in the caller)."
  type        = string
  default     = null
}

variable "source_code_hash" {
  description = "Base64-encoded SHA256 of the deployment package, used by Lambda to detect code changes. Defaults to null, in which case this module computes it from `filename` via `filebase64sha256` when `filename` is set. Pass this explicitly if the package hash is produced by a separate build/CI step rather than a local file this module can read."
  type        = string
  default     = null
}

variable "image_uri" {
  description = "URI of the container image in ECR, e.g. \"<account>.dkr.ecr.<region>.amazonaws.com/<repo>:<tag>\". Required when package_type is \"Image\"."
  type        = string
  default     = null
}

variable "handler" {
  description = "Function entrypoint, e.g. \"index.handler\". Required when package_type is \"Zip\"; must be omitted for \"Image\" (the container image's own ENTRYPOINT/CMD is used instead)."
  type        = string
  default     = null
}

variable "runtime" {
  description = "Lambda runtime identifier, e.g. \"nodejs22.x\", \"python3.13\". Required when package_type is \"Zip\"; must be omitted for \"Image\"."
  type        = string
  default     = null
}

variable "architectures" {
  description = "Instruction set architecture for the function. A list for provider-API compatibility, but Lambda currently accepts exactly one value: \"x86_64\" or \"arm64\". Defaults to [\"x86_64\"]; arm64 (Graviton2) is generally cheaper and often faster for CPU-bound workloads."
  type        = list(string)
  default     = ["x86_64"]

  validation {
    condition     = length(var.architectures) == 1 && contains(["x86_64", "arm64"], var.architectures[0])
    error_message = "architectures must contain exactly one value, either \"x86_64\" or \"arm64\"."
  }
}

variable "memory_size" {
  description = "Memory allocated to the function, in MB. Lambda scales CPU proportionally with memory, so this also governs compute power. Defaults to 256."
  type        = number
  default     = 256

  validation {
    condition     = var.memory_size >= 128 && var.memory_size <= 10240
    error_message = "memory_size must be between 128 and 10240 MB."
  }
}

variable "timeout" {
  description = "Maximum execution time for the function, in seconds. Defaults to 10."
  type        = number
  default     = 10

  validation {
    condition     = var.timeout >= 1 && var.timeout <= 900
    error_message = "timeout must be between 1 and 900 seconds."
  }
}

variable "environment_variables" {
  description = "Environment variables for the function, as name => value. Marked sensitive: Lambda's environment block has no way to distinguish plain config from secret values the way Cloud Run's Secret Manager references do, so this entire map is treated as potentially sensitive and kept out of plan/apply console output. For genuine secrets, consider having the function fetch them from AWS Secrets Manager or SSM Parameter Store at runtime instead of passing them through Terraform state at all."
  type        = map(string)
  sensitive   = true
  default     = {}
}

variable "kms_key_arn" {
  description = "ARN of a customer-managed KMS key used to encrypt environment variables at rest. Defaults to null, in which case AWS uses its default Lambda service key."
  type        = string
  default     = null
}

variable "reserved_concurrent_executions" {
  description = "Reserved concurrency limit for the function. Defaults to null (unreserved, sharing the account's pooled concurrency)."
  type        = number
  default     = null
}

variable "vpc_config" {
  description = <<-EOT
    VPC configuration for the function. Defaults to null (no VPC attachment,
    the common case for functions that only need AWS API access). When set,
    this module additionally attaches AWSLambdaVPCAccessExecutionRole to the
    execution role, since that ENI-management permission is only needed - and
    only requested - for VPC-attached functions.

    - `subnet_ids`         (required) Subnet IDs the function's ENIs attach to, e.g. from `aws-vpc-module`.
    - `security_group_ids` (required) Security group IDs applied to the function's ENIs.
  EOT
  type = object({
    subnet_ids         = list(string)
    security_group_ids = list(string)
  })
  default = null
}

variable "additional_policy_arns" {
  description = "Additional IAM managed policy ARNs to attach to the execution role, beyond AWSLambdaBasicExecutionRole (and AWSLambdaVPCAccessExecutionRole when vpc_config is set). This module does not attempt to synthesize fine-grained inline policies for every AWS service a function might call - attach your own managed policies here, or build a bespoke policy document in the caller and pass its ARN."
  type        = list(string)
  default     = []
}

variable "create_function_url" {
  description = "Whether to create a Lambda Function URL for this function. Defaults to false - most functions are invoked by another AWS service (S3, EventBridge, SQS, API Gateway...) via a trigger wired up outside this module, not over a direct HTTPS endpoint."
  type        = bool
  default     = false
}

variable "function_url_auth_type" {
  description = "Authorization type for the Function URL: \"AWS_IAM\" (callers must sign requests with SigV4 and hold lambda:InvokeFunctionUrl) or \"NONE\" (fully public). Defaults to \"AWS_IAM\" - public access requires an explicit, conscious opt-in. Only used when create_function_url is true."
  type        = string
  default     = "AWS_IAM"

  validation {
    condition     = contains(["AWS_IAM", "NONE"], var.function_url_auth_type)
    error_message = "function_url_auth_type must be either \"AWS_IAM\" or \"NONE\"."
  }
}

variable "function_url_cors" {
  description = <<-EOT
    CORS configuration for the Function URL. Defaults to null (no CORS headers
    added). Only used when create_function_url is true.

    - `allow_origins`     (optional) List of allowed origins.
    - `allow_methods`     (optional) List of allowed HTTP methods.
    - `allow_headers`     (optional) List of allowed headers.
    - `expose_headers`    (optional) List of headers exposed to the caller.
    - `max_age`           (optional) Max age, in seconds, for preflight cache.
    - `allow_credentials` (optional) Whether to allow credentials.
  EOT
  type = object({
    allow_origins     = optional(list(string))
    allow_methods     = optional(list(string))
    allow_headers     = optional(list(string))
    expose_headers    = optional(list(string))
    max_age           = optional(number)
    allow_credentials = optional(bool)
  })
  default = null
}

variable "tags" {
  description = "Tags to apply to all resources created by this module."
  type        = map(string)
  default     = {}
}
