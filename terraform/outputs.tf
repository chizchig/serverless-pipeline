# Outputs for Serverless Data Ingestion Pipeline

output "data_lake_bucket" {
  description = "S3 bucket for data lake"
  value       = aws_s3_bucket.data_lake.id
}

output "data_lake_bucket_arn" {
  description = "ARN of the S3 data lake bucket"
  value       = aws_s3_bucket.data_lake.arn
}

output "processing_queue_url" {
  description = "URL of the processing SQS queue"
  value       = aws_sqs_queue.processing_queue.url
}

output "processing_queue_arn" {
  description = "ARN of the processing SQS queue"
  value       = aws_sqs_queue.processing_queue.arn
}

output "processing_dlq_url" {
  description = "URL of the processing DLQ"
  value       = aws_sqs_queue.processing_dlq.url
}

output "transformation_queue_url" {
  description = "URL of the transformation SQS queue"
  value       = aws_sqs_queue.transformation_queue.url
}

output "file_metadata_table" {
  description = "Name of the file metadata DynamoDB table"
  value       = aws_dynamodb_table.file_metadata.name
}

output "file_metadata_table_arn" {
  description = "ARN of the file metadata DynamoDB table"
  value       = aws_dynamodb_table.file_metadata.arn
}

output "audit_log_table" {
  description = "Name of the audit log DynamoDB table"
  value       = aws_dynamodb_table.audit_log.name
}

output "validation_lambda_name" {
  description = "Name of the validation Lambda function"
  value       = aws_lambda_function.validation.function_name
}

output "validation_lambda_arn" {
  description = "ARN of the validation Lambda function"
  value       = aws_lambda_function.validation.arn
}

output "transformation_lambda_name" {
  description = "Name of the transformation Lambda function"
  value       = aws_lambda_function.transformation.function_name
}

output "transformation_lambda_arn" {
  description = "ARN of the transformation Lambda function"
  value       = aws_lambda_function.transformation.arn
}

output "sns_topic_arn" {
  description = "ARN of the SNS notification topic"
  value       = aws_sns_topic.pipeline_notifications.arn
}

output "kms_key_arn" {
  description = "ARN of the KMS encryption key"
  value       = aws_kms_key.pipeline.arn
}

output "cloudwatch_log_groups" {
  description = "CloudWatch log group names"
  value = {
    validation     = aws_cloudwatch_log_group.validation_lambda.name
    transformation = aws_cloudwatch_log_group.transformation_lambda.name
  }
}
