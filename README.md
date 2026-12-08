<p align="center">
  <a href="https://aircloud.com.pl"><img src=".github/assets/banner.png" alt="AIRCLOUD: DevOps, cloud and AI engineering" width="100%"></a>
</p>

# aws-lambda-module

**AWS Lambda function Terraform module — own execution role, Zip or container image, aws 6.x, CI-validated.**

[![CI](https://github.com/AIRCLOUD-PL/aws-lambda-module/actions/workflows/ci.yml/badge.svg)](https://github.com/AIRCLOUD-PL/aws-lambda-module/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/AIRCLOUD-PL/aws-lambda-module?sort=semver)](https://github.com/AIRCLOUD-PL/aws-lambda-module/releases)

This Terraform module creates a single [Lambda function](https://docs.aws.amazon.com/lambda/) (`aws_lambda_function`), along with the IAM execution role Lambda requires but does not provide automatically - the same pattern this catalog's [`aws-eks-module`](https://github.com/AIRCLOUD-PL/aws-eks-module) uses for its cluster/node-group roles. Callers pass a deployment package or container image; they never need to construct the trust policy or attach the base execution permissions themselves.

## Features

- **Own IAM execution role**: trusted by `lambda.amazonaws.com`, with `AWSLambdaBasicExecutionRole` attached by default; `AWSLambdaVPCAccessExecutionRole` attached automatically (and only) when `vpc_config` is set
- **Zip or container image deployment**: `package_type = "Zip"` (`filename` + `handler` + `runtime`) or `"Image"` (`image_uri`, from ECR) - mutually exclusive, enforced with a resource `precondition`
- **Optional Lambda Function URL**: a single native resource (`aws_lambda_function_url`) for a direct HTTPS endpoint, instead of this module wiring up API Gateway/EventBridge/ALB; `AWS_IAM` auth by default, `NONE` (public) requires an explicit opt-in plus the resource policy AWS mandates for it
- **`additional_policy_arns`** to attach extra IAM managed policies without this module trying to synthesize least-privilege inline policies per AWS service
- **Configurable architecture, memory, timeout, reserved concurrency, and KMS key** for environment variable encryption
- **Enterprise ready**: pinned provider version, no plaintext secret handling beyond what Lambda itself requires

## Usage

Pin the module to a release tag:

```hcl
module "lambda" {
  source = "git::https://github.com/AIRCLOUD-PL/aws-lambda-module.git?ref=v1.0.0"

  function_name = "api-handler"
  handler       = "index.handler"
  runtime       = "nodejs22.x"
  filename      = data.archive_file.lambda.output_path

  environment_variables = {
    LOG_LEVEL = "info"
  }
}
```

All inputs and outputs are listed below ([Inputs](#inputs), [Outputs](#outputs)). Worked examples live in [`examples/`](examples/):
[`basic`](examples/basic) (Zip package built from committed source via the `archive` provider) and [`complete`](examples/complete) (container image, VPC attachment, extra managed policy, public-capable Function URL with CORS).

## Security Features

- **Dedicated execution role per function**, scoped to `AWSLambdaBasicExecutionRole` by default (CloudWatch Logs only) - broader access is always an explicit `additional_policy_arns` entry, never a module default.
- **VPC execution permissions are conditional**: `AWSLambdaVPCAccessExecutionRole` (ENI create/describe/delete) is attached only when `vpc_config` is set, not unconditionally - a function with no VPC attachment gets no ENI-management privilege it doesn't need.
- **`environment_variables` is `sensitive = true` end-to-end**: unlike this catalog's [`gcp-cloud-run-module`](https://github.com/AIRCLOUD-PL/gcp-cloud-run-module), which can reference Secret Manager directly from the resource, Lambda's `environment` block has no equivalent "reference, don't embed" mechanism - every entry is treated as potentially sensitive and kept out of plan/apply console output. True secrets are still better fetched from Secrets Manager/SSM Parameter Store at runtime than passed through this map.
- **Function URL defaults to `AWS_IAM` auth**: a fully public (`"NONE"`) URL is always an explicit, visible opt-in, mirroring this catalog's general pattern of keeping public access out of module defaults (see also `gcp-cloud-run-module`'s `invoker_members`).
- **Out of scope by design**: this module does not create or manage a CloudWatch Log Group. Left unmanaged, Lambda auto-creates one with no retention limit and the account default KMS key; if you need bounded retention or a customer-managed key on the log group itself (not just on environment variables), create an `aws_cloudwatch_log_group` named `/aws/lambda/<function_name>` alongside this module, before first invocation.

## Contributing

See the [catalog-wide contribution guide](https://github.com/AIRCLOUD-PL/.github/blob/main/.github/CONTRIBUTING.md) — this repo inherits it automatically and doesn't need its own copy.

## License

MIT — see [LICENSE](LICENSE).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | 6.75.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_iam_role.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy_attachment.additional](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.basic_execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.vpc_access](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_lambda_function.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_function) | resource |
| [aws_lambda_function_url.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_function_url) | resource |
| [aws_lambda_permission.function_url_public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_permission) | resource |
| [aws_iam_policy_document.assume_role](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_additional_policy_arns"></a> [additional\_policy\_arns](#input\_additional\_policy\_arns) | Additional IAM managed policy ARNs to attach to the execution role, beyond AWSLambdaBasicExecutionRole (and AWSLambdaVPCAccessExecutionRole when vpc\_config is set). This module does not attempt to synthesize fine-grained inline policies for every AWS service a function might call - attach your own managed policies here, or build a bespoke policy document in the caller and pass its ARN. | `list(string)` | `[]` | no |
| <a name="input_architectures"></a> [architectures](#input\_architectures) | Instruction set architecture for the function. A list for provider-API compatibility, but Lambda currently accepts exactly one value: "x86\_64" or "arm64". Defaults to ["x86\_64"]; arm64 (Graviton2) is generally cheaper and often faster for CPU-bound workloads. | `list(string)` | <pre>[<br/>  "x86_64"<br/>]</pre> | no |
| <a name="input_create_function_url"></a> [create\_function\_url](#input\_create\_function\_url) | Whether to create a Lambda Function URL for this function. Defaults to false - most functions are invoked by another AWS service (S3, EventBridge, SQS, API Gateway...) via a trigger wired up outside this module, not over a direct HTTPS endpoint. | `bool` | `false` | no |
| <a name="input_description"></a> [description](#input\_description) | Description of the Lambda function. | `string` | `null` | no |
| <a name="input_environment_variables"></a> [environment\_variables](#input\_environment\_variables) | Environment variables for the function, as name => value. Marked sensitive: Lambda's environment block has no way to distinguish plain config from secret values the way Cloud Run's Secret Manager references do, so this entire map is treated as potentially sensitive and kept out of plan/apply console output. For genuine secrets, consider having the function fetch them from AWS Secrets Manager or SSM Parameter Store at runtime instead of passing them through Terraform state at all. | `map(string)` | `{}` | no |
| <a name="input_filename"></a> [filename](#input\_filename) | Path to the local deployment package (.zip). Required when package\_type is "Zip". This module does not upload to S3 or build the archive - point this at a zip your build/CI step already produced (e.g. via an `archive_file` data source in the caller). | `string` | `null` | no |
| <a name="input_function_name"></a> [function\_name](#input\_function\_name) | Name of the Lambda function. Also used as a prefix for the IAM execution role this module creates. | `string` | n/a | yes |
| <a name="input_function_url_auth_type"></a> [function\_url\_auth\_type](#input\_function\_url\_auth\_type) | Authorization type for the Function URL: "AWS\_IAM" (callers must sign requests with SigV4 and hold lambda:InvokeFunctionUrl) or "NONE" (fully public). Defaults to "AWS\_IAM" - public access requires an explicit, conscious opt-in. Only used when create\_function\_url is true. | `string` | `"AWS_IAM"` | no |
| <a name="input_function_url_cors"></a> [function\_url\_cors](#input\_function\_url\_cors) | CORS configuration for the Function URL. Defaults to null (no CORS headers<br/>added). Only used when create\_function\_url is true.<br/><br/>- `allow_origins`     (optional) List of allowed origins.<br/>- `allow_methods`     (optional) List of allowed HTTP methods.<br/>- `allow_headers`     (optional) List of allowed headers.<br/>- `expose_headers`    (optional) List of headers exposed to the caller.<br/>- `max_age`           (optional) Max age, in seconds, for preflight cache.<br/>- `allow_credentials` (optional) Whether to allow credentials. | <pre>object({<br/>    allow_origins     = optional(list(string))<br/>    allow_methods     = optional(list(string))<br/>    allow_headers     = optional(list(string))<br/>    expose_headers    = optional(list(string))<br/>    max_age           = optional(number)<br/>    allow_credentials = optional(bool)<br/>  })</pre> | `null` | no |
| <a name="input_handler"></a> [handler](#input\_handler) | Function entrypoint, e.g. "index.handler". Required when package\_type is "Zip"; must be omitted for "Image" (the container image's own ENTRYPOINT/CMD is used instead). | `string` | `null` | no |
| <a name="input_image_uri"></a> [image\_uri](#input\_image\_uri) | URI of the container image in ECR, e.g. "<account>.dkr.ecr.<region>.amazonaws.com/<repo>:<tag>". Required when package\_type is "Image". | `string` | `null` | no |
| <a name="input_kms_key_arn"></a> [kms\_key\_arn](#input\_kms\_key\_arn) | ARN of a customer-managed KMS key used to encrypt environment variables at rest. Defaults to null, in which case AWS uses its default Lambda service key. | `string` | `null` | no |
| <a name="input_memory_size"></a> [memory\_size](#input\_memory\_size) | Memory allocated to the function, in MB. Lambda scales CPU proportionally with memory, so this also governs compute power. Defaults to 256. | `number` | `256` | no |
| <a name="input_package_type"></a> [package\_type](#input\_package\_type) | Deployment package type: "Zip" (filename + handler + runtime) or "Image" (image\_uri, a container image in ECR). Defaults to "Zip". | `string` | `"Zip"` | no |
| <a name="input_reserved_concurrent_executions"></a> [reserved\_concurrent\_executions](#input\_reserved\_concurrent\_executions) | Reserved concurrency limit for the function. Defaults to null (unreserved, sharing the account's pooled concurrency). | `number` | `null` | no |
| <a name="input_runtime"></a> [runtime](#input\_runtime) | Lambda runtime identifier, e.g. "nodejs22.x", "python3.13". Required when package\_type is "Zip"; must be omitted for "Image". | `string` | `null` | no |
| <a name="input_source_code_hash"></a> [source\_code\_hash](#input\_source\_code\_hash) | Base64-encoded SHA256 of the deployment package, used by Lambda to detect code changes. Defaults to null, in which case this module computes it from `filename` via `filebase64sha256` when `filename` is set. Pass this explicitly if the package hash is produced by a separate build/CI step rather than a local file this module can read. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to all resources created by this module. | `map(string)` | `{}` | no |
| <a name="input_timeout"></a> [timeout](#input\_timeout) | Maximum execution time for the function, in seconds. Defaults to 10. | `number` | `10` | no |
| <a name="input_vpc_config"></a> [vpc\_config](#input\_vpc\_config) | VPC configuration for the function. Defaults to null (no VPC attachment,<br/>the common case for functions that only need AWS API access). When set,<br/>this module additionally attaches AWSLambdaVPCAccessExecutionRole to the<br/>execution role, since that ENI-management permission is only needed - and<br/>only requested - for VPC-attached functions.<br/><br/>- `subnet_ids`         (required) Subnet IDs the function's ENIs attach to, e.g. from `aws-vpc-module`.<br/>- `security_group_ids` (required) Security group IDs applied to the function's ENIs. | <pre>object({<br/>    subnet_ids         = list(string)<br/>    security_group_ids = list(string)<br/>  })</pre> | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_execution_role_arn"></a> [execution\_role\_arn](#output\_execution\_role\_arn) | ARN of the IAM execution role created for the function (trusted by lambda.amazonaws.com). |
| <a name="output_execution_role_name"></a> [execution\_role\_name](#output\_execution\_role\_name) | Name of the IAM execution role created for the function. |
| <a name="output_function_arn"></a> [function\_arn](#output\_function\_arn) | ARN of the Lambda function. |
| <a name="output_function_name"></a> [function\_name](#output\_function\_name) | Name of the Lambda function. |
| <a name="output_function_url"></a> [function\_url](#output\_function\_url) | HTTPS endpoint of the Lambda Function URL, or null when create\_function\_url is false. |
| <a name="output_invoke_arn"></a> [invoke\_arn](#output\_invoke\_arn) | ARN used to invoke the function from API Gateway or other AWS service integrations (the version-qualified invoke ARN). |
<!-- END_TF_DOCS -->
