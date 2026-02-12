# Observable Serverless Data Ingestion Pipeline

![Architecture](docs/architecture-diagram.png)

## Overview

This project demonstrates a fully serverless, observable data ingestion pipeline built on AWS. The pipeline processes data from multiple sources, applies transformations, and stores results in various destinations. It implements comprehensive monitoring with CloudWatch, X-Ray, and custom metrics for full observability.

## Key Features

- **Fully Serverless**: No server management with AWS Lambda, S3, DynamoDB, SQS, and SNS
- **Event-Driven Architecture**: S3 event notifications trigger processing pipelines
- **Scalable Processing**: SQS queues provide buffering and parallel processing
- **Observable**: CloudWatch metrics, logs, and X-Ray tracing throughout the pipeline
- **Error Handling**: Dead Letter Queues (DLQ) for failed message handling
- **Data Transformation**: Multi-stage processing with validation and enrichment
- **Cost-Optimized**: Pay-per-use pricing model with automatic scaling

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                                Data Sources                                          │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐                │
│  │   Web       │  │   Mobile    │  │   IoT       │  │   Third-    │                │
│  │   Apps      │  │   Apps      │  │   Devices   │  │   Party     │                │
│  │             │  │             │  │             │  │   APIs      │                │
│  └─────────────┘  └─────────────┘  └─────────────┘  └─────────────┘                │
└─────────────────────────────────────────────────────────────────────────────────────┘
                                          │
                                          ▼
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                              Ingestion Layer                                         │
│  ┌─────────────────────────────────────────────────────────────────────────────┐   │
│  │                         Amazon API Gateway (REST)                            │   │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐        │   │
│  │  │   Rate      │  │   Request   │  │   API Key   │  │   WAF       │        │   │
│  │  │   Limiting  │  │  Validation │  │   Auth      │  │ Protection  │        │   │
│  │  └─────────────┘  └─────────────┘  └─────────────┘  └─────────────┘        │   │
│  └─────────────────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────────────────┘
                                          │
                                          ▼
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                              Storage Layer                                           │
│  ┌─────────────────────────────────────────────────────────────────────────────┐   │
│  │                         Amazon S3 (Raw Data Lake)                            │   │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐        │   │
│  │  │  incoming/  │  │  staging/   │  │  processed/ │  │  archived/  │        │   │
│  │  │  (raw data) │  │(validation) │  │(transformed)│  │(long-term)  │        │   │
│  │  └─────────────┘  └─────────────┘  └─────────────┘  └─────────────┘        │   │
│  └─────────────────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────────────────┘
                                          │
                    ┌─────────────────────┼─────────────────────┐
                    │                     │                     │
                    ▼                     ▼                     ▼
┌─────────────────────────┐ ┌─────────────────────────┐ ┌─────────────────────────┐
│   Event Processing      │ │   Batch Processing      │ │   Real-time Processing  │
│   (S3 Events → SNS)     │ │   (S3 → SQS → Lambda)   │ │   (Kinesis → Lambda)    │
└─────────────────────────┘ └─────────────────────────┘ └─────────────────────────┘
                    │                     │                     │
                    └─────────────────────┼─────────────────────┘
                                          ▼
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                            Processing Layer                                          │
│  ┌─────────────────────────────────────────────────────────────────────────────┐   │
│  │                    AWS Lambda Functions                                      │   │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐        │   │
│  │  │  Validation │  │Transformation│  │  Enrichment │  │  Aggregation│        │   │
│  │  │   Lambda    │  │   Lambda    │  │   Lambda    │  │   Lambda    │        │   │
│  │  │             │  │             │  │             │  │             │        │   │
│  │  │ • Schema    │  │ • Format    │  │ • GeoIP     │  │ • Metrics   │        │   │
│  │  │   validation│  │   conversion│  │ • User      │  │ • Rollups   │        │   │
│  │  │ • Data      │  │ • PII       │  │   profiling │  │ • Summaries │        │   │
│  │  │   quality   │  │   masking   │  │ • Reference │  │             │        │   │
│  │  │             │  │             │  │   data      │  │             │        │   │
│  │  └─────────────┘  └─────────────┘  └─────────────┘  └─────────────┘        │   │
│  └─────────────────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────────────────┘
                                          │
                    ┌─────────────────────┼─────────────────────┐
                    │                     │                     │
                    ▼                     ▼                     ▼
┌─────────────────────────┐ ┌─────────────────────────┐ ┌─────────────────────────┐
│   Amazon DynamoDB       │ │   Amazon S3             │ │   Amazon OpenSearch     │
│   (Metadata & State)    │ │   (Processed Data)      │ │   (Search & Analytics)  │
│                         │ │                         │ │                         │
│  ┌─────────────────┐    │ │  ┌─────────────────┐    │ │  ┌─────────────────┐    │
│  │ • File metadata │    │ │  │ • Parquet files │    │ │  │ • Full-text     │    │
│  │ • Processing    │    │ │  │ • JSON datasets │    │ │  │   search        │    │
│  │   state         │    │ │  │ • CSV exports   │    │ │  │ • Aggregations  │    │
│  │ • Audit logs    │    │ │  │ • Partitioned   │    │ │  │ • Dashboards    │    │
│  │ • Error tracking│    │ │  │   by date       │    │ │  │                 │    │
│  └─────────────────┘    │ │  └─────────────────┘    │ │  └─────────────────┘    │
└─────────────────────────┘ └─────────────────────────┘ └─────────────────────────┘
```

## Project Structure

```
serverless-pipeline/
├── terraform/                    # Infrastructure as Code
│   ├── modules/
│   │   ├── s3/                  # S3 buckets and notifications
│   │   ├── lambda/              # Lambda functions
│   │   ├── sqs/                 # SQS queues and DLQs
│   │   ├── dynamodb/            # DynamoDB tables
│   │   ├── sns/                 # SNS topics
│   │   ├── apigateway/          # API Gateway
│   │   ├── cloudwatch/          # Monitoring and alarms
│   │   └── xray/                # Distributed tracing
│   ├── environments/
│   │   ├── dev/
│   │   ├── staging/
│   │   └── prod/
│   └── main.tf
├── lambda-functions/            # Lambda function code
│   ├── validation/              # Data validation function
│   ├── transformation/          # Data transformation function
│   ├── enrichment/              # Data enrichment function
│   ├── aggregation/             # Data aggregation function
│   └── common/                  # Shared utilities
├── docs/                        # Documentation
│   ├── architecture.md
│   ├── deployment-guide.md
│   └── runbooks/
└── scripts/                     # Automation scripts
    ├── deploy.sh
    ├── test-pipeline.sh
    └── generate-test-data.py
```

## Technology Stack

| Component | AWS Service |
|-----------|-------------|
| API Layer | API Gateway |
| Storage | S3, DynamoDB |
| Processing | Lambda |
| Queuing | SQS |
| Messaging | SNS |
| Search | OpenSearch |
| Monitoring | CloudWatch, X-Ray |
| IaC | Terraform |

## Quick Start

### Prerequisites

- AWS CLI configured with appropriate credentials
- Terraform >= 1.5.0
- Python >= 3.9
- AWS SAM CLI (optional, for local testing)

### Deployment

1. **Clone the repository**
   ```bash
   git clone https://github.com/yourusername/serverless-pipeline.git
   cd serverless-pipeline
   ```

2. **Deploy infrastructure**
   ```bash
   cd terraform/environments/dev
   terraform init
   terraform plan
   terraform apply
   ```

3. **Deploy Lambda functions**
   ```bash
   cd ../../../scripts
   ./deploy.sh
   ```

4. **Test the pipeline**
   ```bash
   ./test-pipeline.sh
   ```

## Key Components

### S3 Event Notification

```json
{
  "LambdaFunctionConfigurations": [
    {
      "Id": "IncomingDataTrigger",
      "LambdaFunctionArn": "arn:aws:lambda:us-west-2:123456789:function:validation-function",
      "Events": ["s3:ObjectCreated:*"],
      "Filter": {
        "KeyFilterRules": [
          {
            "Name": "prefix",
            "Value": "incoming/"
          }
        ]
      }
    }
  ]
}
```

### SQS Queue Configuration

```json
{
  "QueueName": "processing-queue",
  "Attributes": {
    "VisibilityTimeout": "300",
    "MessageRetentionPeriod": "1209600",
    "ReceiveMessageWaitTimeSeconds": "20",
    "RedrivePolicy": {
      "deadLetterTargetArn": "arn:aws:sqs:us-west-2:123456789:processing-dlq",
      "maxReceiveCount": 3
    }
  }
}
```

### Lambda Function (Python)

```python
import json
import boto3
import os
from aws_xray_sdk.core import xray_recorder, patch_all
from aws_xray_sdk.core import patch

# Enable X-Ray tracing
patch_all()

s3 = boto3.client('s3')
sqs = boto3.client('sqs')
dynamodb = boto3.resource('dynamodb')

@xray_recorder.capture('lambda_handler')
def lambda_handler(event, context):
    """
    Process S3 events and validate incoming data
    """
    # Get queue URL from environment
    queue_url = os.environ['PROCESSING_QUEUE_URL']
    table_name = os.environ['METADATA_TABLE_NAME']
    
    table = dynamodb.Table(table_name)
    
    processed_records = []
    failed_records = []
    
    for record in event['Records']:
        try:
            # Extract S3 event details
            bucket = record['s3']['bucket']['name']
            key = record['s3']['object']['key']
            
            # Log with X-Ray subsegment
            with xray_recorder.capture('process_record'):
                # Get object metadata
                response = s3.head_object(Bucket=bucket, Key=key)
                
                # Validate file size
                file_size = response['ContentLength']
                if file_size > 100 * 1024 * 1024:  # 100MB limit
                    raise ValueError(f"File too large: {file_size} bytes")
                
                # Validate content type
                content_type = response['ContentType']
                allowed_types = ['application/json', 'text/csv', 'application/parquet']
                if content_type not in allowed_types:
                    raise ValueError(f"Invalid content type: {content_type}")
                
                # Send to processing queue
                message = {
                    'bucket': bucket,
                    'key': key,
                    'size': file_size,
                    'content_type': content_type,
                    'timestamp': record['eventTime']
                }
                
                sqs.send_message(
                    QueueUrl=queue_url,
                    MessageBody=json.dumps(message),
                    MessageAttributes={
                        'FileType': {
                            'StringValue': content_type,
                            'DataType': 'String'
                        }
                    }
                )
                
                # Record metadata in DynamoDB
                table.put_item(Item={
                    'file_id': key,
                    'bucket': bucket,
                    'status': 'queued',
                    'size': file_size,
                    'content_type': content_type,
                    'timestamp': record['eventTime']
                })
                
                processed_records.append(key)
                
        except Exception as e:
            print(f"Error processing record: {str(e)}")
            failed_records.append({
                'key': key,
                'error': str(e)
            })
            # Send to DLQ for manual review
            send_to_dlq(record, str(e))
    
    # Publish metrics to CloudWatch
    publish_metrics(len(processed_records), len(failed_records))
    
    return {
        'statusCode': 200,
        'body': json.dumps({
            'processed': len(processed_records),
            'failed': len(failed_records),
            'processed_records': processed_records,
            'failed_records': failed_records
        })
    }

def send_to_dlq(record, error_message):
    """Send failed records to Dead Letter Queue"""
    dlq_url = os.environ['DLQ_URL']
    sqs.send_message(
        QueueUrl=dlq_url,
        MessageBody=json.dumps({
            'original_record': record,
            'error': error_message,
            'timestamp': boto3.client('sts').get_caller_identity()['Account']
        })
    )

def publish_metrics(processed_count, failed_count):
    """Publish custom metrics to CloudWatch"""
    cloudwatch = boto3.client('cloudwatch')
    
    cloudwatch.put_metric_data(
        Namespace='DataPipeline',
        MetricData=[
            {
                'MetricName': 'RecordsProcessed',
                'Value': processed_count,
                'Unit': 'Count'
            },
            {
                'MetricName': 'RecordsFailed',
                'Value': failed_count,
                'Unit': 'Count'
            }
        ]
    )
```

## Observability

### CloudWatch Dashboard

```json
{
  "widgets": [
    {
      "type": "metric",
      "properties": {
        "metrics": [
          ["DataPipeline", "RecordsProcessed", { "stat": "Sum" }],
          [".", "RecordsFailed", { "stat": "Sum" }]
        ],
        "period": 300,
        "title": "Pipeline Throughput",
        "region": "us-west-2"
      }
    },
    {
      "type": "metric",
      "properties": {
        "metrics": [
          ["AWS/Lambda", "Duration", "FunctionName", "validation-function", { "stat": "Average" }]
        ],
        "period": 300,
        "title": "Lambda Duration",
        "region": "us-west-2"
      }
    }
  ]
}
```

### X-Ray Service Map

The pipeline generates X-Ray traces for:
- API Gateway requests
- Lambda function invocations
- S3 operations
- DynamoDB queries
- SQS message processing

### CloudWatch Alarms

```json
{
  "AlarmName": "HighFailureRate",
  "AlarmDescription": "Alarm when failure rate exceeds 5%",
  "MetricName": "RecordsFailed",
  "Namespace": "DataPipeline",
  "Statistic": "Sum",
  "Period": 300,
  "EvaluationPeriods": 2,
  "Threshold": 50,
  "ComparisonOperator": "GreaterThanThreshold"
}
```

## Interview Discussion Points

1. **Event-Driven Benefits**: Explain advantages of event-driven vs polling architectures
2. **Error Handling**: Discuss DLQ patterns and retry strategies
3. **Observability**: Explain the three pillars and their implementation
4. **Cost Optimization**: Discuss S3 Intelligent-Tiering and Lambda concurrency limits
5. **Scalability**: Explain how SQS provides backpressure and parallelization

## License

MIT License - See LICENSE file for details
