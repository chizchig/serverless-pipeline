# Observable Serverless Data Ingestion Pipeline - Terraform Configuration

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  backend "s3" {
    bucket         = "serverless-pipeline-terraform-state"
    key            = "infrastructure/terraform.tfstate"
    region         = "us-west-2"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "serverless-pipeline"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# KMS Key for encryption
resource "aws_kms_key" "pipeline" {
  description             = "KMS key for serverless pipeline encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  tags = {
    Name = "${var.project_name}-kms-key"
  }
}

resource "aws_kms_alias" "pipeline" {
  name          = "alias/${var.project_name}"
  target_key_id = aws_kms_key.pipeline.key_id
}

# S3 Buckets
# Raw data bucket
resource "aws_s3_bucket" "data_lake" {
  bucket = "${var.project_name}-data-lake-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_versioning" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.pipeline.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  rule {
    id     = "transition-to-ia"
    status = "Enabled"

    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }

    transition {
      days          = 90
      storage_class = "GLACIER"
    }

    expiration {
      days = 365
    }
  }
}

resource "aws_s3_bucket_public_access_block" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# S3 Bucket folders (using empty objects)
resource "aws_s3_object" "incoming_folder" {
  bucket  = aws_s3_bucket.data_lake.id
  key     = "incoming/"
  content = ""
}

resource "aws_s3_object" "staging_folder" {
  bucket  = aws_s3_bucket.data_lake.id
  key     = "staging/"
  content = ""
}

resource "aws_s3_object" "processed_folder" {
  bucket  = aws_s3_bucket.data_lake.id
  key     = "processed/"
  content = ""
}

resource "aws_s3_object" "archived_folder" {
  bucket  = aws_s3_bucket.data_lake.id
  key     = "archived/"
  content = ""
}

resource "aws_s3_object" "error_folder" {
  bucket  = aws_s3_bucket.data_lake.id
  key     = "error/"
  content = ""
}

# DynamoDB Tables
# Metadata table
resource "aws_dynamodb_table" "file_metadata" {
  name         = "${var.project_name}-file-metadata"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "file_id"
  range_key    = "timestamp"

  attribute {
    name = "file_id"
    type = "S"
  }

  attribute {
    name = "timestamp"
    type = "S"
  }

  attribute {
    name = "status"
    type = "S"
  }

  global_secondary_index {
    name            = "status-index"
    hash_key        = "status"
    range_key       = "timestamp"
    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = var.environment == "prod"
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.pipeline.arn
  }

  tags = {
    Name = "${var.project_name}-file-metadata"
  }
}

# Audit log table
resource "aws_dynamodb_table" "audit_log" {
  name         = "${var.project_name}-audit-log"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "log_id"
  range_key    = "timestamp"

  attribute {
    name = "log_id"
    type = "S"
  }

  attribute {
    name = "timestamp"
    type = "S"
  }

  ttl {
    attribute_name = "expiration_time"
    enabled        = true
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.pipeline.arn
  }

  tags = {
    Name = "${var.project_name}-audit-log"
  }
}

# SQS Queues
# Main processing queue
resource "aws_sqs_queue" "processing_queue" {
  name                       = "${var.project_name}-processing-queue"
  visibility_timeout_seconds = 300
  message_retention_seconds  = 1209600 # 14 days
  receive_wait_time_seconds  = 20

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.processing_dlq.arn
    maxReceiveCount     = 3
  })

  kms_master_key_id = aws_kms_key.pipeline.arn

  tags = {
    Name = "${var.project_name}-processing-queue"
  }
}

# Dead Letter Queue
resource "aws_sqs_queue" "processing_dlq" {
  name                      = "${var.project_name}-processing-dlq"
  message_retention_seconds = 1209600

  kms_master_key_id = aws_kms_key.pipeline.arn

  tags = {
    Name = "${var.project_name}-processing-dlq"
  }
}

# Transformation queue
resource "aws_sqs_queue" "transformation_queue" {
  name                       = "${var.project_name}-transformation-queue"
  visibility_timeout_seconds = 300
  message_retention_seconds  = 1209600
  receive_wait_time_seconds  = 20

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.transformation_dlq.arn
    maxReceiveCount     = 3
  })

  kms_master_key_id = aws_kms_key.pipeline.arn

  tags = {
    Name = "${var.project_name}-transformation-queue"
  }
}

resource "aws_sqs_queue" "transformation_dlq" {
  name                      = "${var.project_name}-transformation-dlq"
  message_retention_seconds = 1209600

  kms_master_key_id = aws_kms_key.pipeline.arn

  tags = {
    Name = "${var.project_name}-transformation-dlq"
  }
}

# SNS Topic for notifications
resource "aws_sns_topic" "pipeline_notifications" {
  name              = "${var.project_name}-notifications"
  kms_master_key_id = aws_kms_key.pipeline.arn

  tags = {
    Name = "${var.project_name}-notifications"
  }
}

resource "aws_sns_topic_subscription" "email_subscription" {
  count     = length(var.notification_emails)
  topic_arn = aws_sns_topic.pipeline_notifications.arn
  protocol  = "email"
  endpoint  = var.notification_emails[count.index]
}

# IAM Role for Lambda functions
resource "aws_iam_role" "lambda_execution_role" {
  name = "${var.project_name}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name = "${var.project_name}-lambda-role"
  }
}

resource "aws_iam_role_policy" "lambda_policy" {
  name = "${var.project_name}-lambda-policy"
  role = aws_iam_role.lambda_execution_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.data_lake.arn,
          "${aws_s3_bucket.data_lake.arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = [
          aws_sqs_queue.processing_queue.arn,
          aws_sqs_queue.processing_dlq.arn,
          aws_sqs_queue.transformation_queue.arn,
          aws_sqs_queue.transformation_dlq.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
          "dynamodb:Query",
          "dynamodb:Scan"
        ]
        Resource = [
          aws_dynamodb_table.file_metadata.arn,
          aws_dynamodb_table.audit_log.arn,
          "${aws_dynamodb_table.file_metadata.arn}/index/*",
          "${aws_dynamodb_table.audit_log.arn}/index/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "sns:Publish"
        ]
        Resource = aws_sns_topic.pipeline_notifications.arn
      },
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "xray:PutTraceSegments",
          "xray:PutTelemetryRecords"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = aws_kms_key.pipeline.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  role       = aws_iam_role.lambda_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "lambda_xray" {
  role       = aws_iam_role.lambda_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/AWSXRayDaemonWriteAccess"
}

# Lambda Functions
# Data source for Lambda functions
data "archive_file" "validation_lambda" {
  type        = "zip"
  source_dir  = "${path.module}/../../lambda-functions/validation"
  output_path = "${path.module}/validation_lambda.zip"
}

data "archive_file" "transformation_lambda" {
  type        = "zip"
  source_dir  = "${path.module}/../../lambda-functions/transformation"
  output_path = "${path.module}/transformation_lambda.zip"
}

# Validation Lambda
resource "aws_lambda_function" "validation" {
  function_name = "${var.project_name}-validation"
  role          = aws_iam_role.lambda_execution_role.arn
  handler       = "index.lambda_handler"
  runtime       = "python3.11"
  timeout       = 300
  memory_size   = 512

  filename         = data.archive_file.validation_lambda.output_path
  source_code_hash = data.archive_file.validation_lambda.output_base64sha256

  environment {
    variables = {
      PROCESSING_QUEUE_URL = aws_sqs_queue.processing_queue.url
      DLQ_URL              = aws_sqs_queue.processing_dlq.url
      METADATA_TABLE_NAME  = aws_dynamodb_table.file_metadata.name
      AUDIT_LOG_TABLE_NAME = aws_dynamodb_table.audit_log.name
      SNS_TOPIC_ARN        = aws_sns_topic.pipeline_notifications.arn
    }
  }

  tracing_config {
    mode = "Active"
  }

  kms_key_arn = aws_kms_key.pipeline.arn

  tags = {
    Name = "${var.project_name}-validation"
  }
}

# Transformation Lambda
resource "aws_lambda_function" "transformation" {
  function_name = "${var.project_name}-transformation"
  role          = aws_iam_role.lambda_execution_role.arn
  handler       = "index.lambda_handler"
  runtime       = "python3.11"
  timeout       = 300
  memory_size   = 1024

  filename         = data.archive_file.transformation_lambda.output_path
  source_code_hash = data.archive_file.transformation_lambda.output_base64sha256

  environment {
    variables = {
      DATA_LAKE_BUCKET    = aws_s3_bucket.data_lake.id
      METADATA_TABLE_NAME = aws_dynamodb_table.file_metadata.name
      AUDIT_LOG_TABLE_NAME = aws_dynamodb_table.audit_log.name
    }
  }

  tracing_config {
    mode = "Active"
  }

  kms_key_arn = aws_kms_key.pipeline.arn

  tags = {
    Name = "${var.project_name}-transformation"
  }
}

# S3 Event Notification for Validation Lambda
resource "aws_s3_bucket_notification" "data_lake_notification" {
  bucket = aws_s3_bucket.data_lake.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.validation.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "incoming/"
  }

  depends_on = [aws_lambda_permission.s3_invoke_validation]
}

resource "aws_lambda_permission" "s3_invoke_validation" {
  statement_id  = "AllowS3Invoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.validation.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.data_lake.arn
}

# SQS Event Source for Transformation Lambda
resource "aws_lambda_event_source_mapping" "transformation_sqs_trigger" {
  event_source_arn = aws_sqs_queue.processing_queue.arn
  function_name    = aws_lambda_function.transformation.arn
  batch_size       = 10
  enabled          = true
}

# CloudWatch Log Groups
resource "aws_cloudwatch_log_group" "validation_lambda" {
  name              = "/aws/lambda/${aws_lambda_function.validation.function_name}"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.pipeline.arn
}

resource "aws_cloudwatch_log_group" "transformation_lambda" {
  name              = "/aws/lambda/${aws_lambda_function.transformation.function_name}"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.pipeline.arn
}

# CloudWatch Alarms
resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  alarm_name          = "${var.project_name}-lambda-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 10
  alarm_description   = "This metric monitors Lambda function errors"
  alarm_actions       = [aws_sns_topic.pipeline_notifications.arn]

  dimensions = {
    FunctionName = aws_lambda_function.validation.function_name
  }
}

resource "aws_cloudwatch_metric_alarm" "dlq_messages" {
  alarm_name          = "${var.project_name}-dlq-messages"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = 300
  statistic           = "Average"
  threshold           = 0
  alarm_description   = "This metric monitors DLQ for failed messages"
  alarm_actions       = [aws_sns_topic.pipeline_notifications.arn]

  dimensions = {
    QueueName = aws_sqs_queue.processing_dlq.name
  }
}

# X-Ray Sampling Rule
resource "aws_xray_sampling_rule" "pipeline" {
  rule_name      = "${var.project_name}-sampling-rule"
  priority       = 1000
  version        = 1
  reservoir_size = 5
  fixed_rate     = 0.1
  url_path       = "*"
  host           = "*"
  http_method    = "*"
  service_type   = "*"
  service_name   = "*"
  resource_arn   = "*"
}
