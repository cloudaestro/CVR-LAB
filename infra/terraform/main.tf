terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  access_key                  = "test"
  secret_key                  = "test"
  region                      = "us-east-1"
  s3_use_path_style          = true
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true

  endpoints {
    s3       = "http://localhost:4566"
    sqs      = "http://localhost:4566"
    dynamodb = "http://localhost:4566"
  }
}

# S3 bucket for vehicle telemetry storage
resource "aws_s3_bucket" "telemetry" {
  bucket = "cvr-telemetry"
}

resource "aws_s3_bucket_versioning" "telemetry" {
  bucket = aws_s3_bucket.telemetry.id
  versioning_configuration {
    status = "Enabled"
  }
}

# SQS queue for async processing
resource "aws_sqs_queue" "telemetry_queue" {
  name                      = "telemetry-processing"
  delay_seconds             = 0
  max_message_size          = 262144
  message_retention_seconds = 1209600
  receive_wait_time_seconds = 10

  tags = {
    Environment = "cvr-lab"
    Purpose     = "telemetry-processing"
  }
}

# DynamoDB table for trip metadata
resource "aws_dynamodb_table" "trips" {
  name           = "trips"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "trip_id"

  attribute {
    name = "trip_id"
    type = "S"
  }

  attribute {
    name = "vehicle_id"
    type = "S"
  }

  global_secondary_index {
    name     = "VehicleIndex"
    hash_key = "vehicle_id"
  }

  tags = {
    Environment = "cvr-lab"
    Purpose     = "trip-metadata"
  }
}

# Outputs for service configuration
output "s3_bucket" {
  value = aws_s3_bucket.telemetry.bucket
}

output "sqs_queue_url" {
  value = aws_sqs_queue.telemetry_queue.url
}

output "dynamodb_table" {
  value = aws_dynamodb_table.trips.name
}