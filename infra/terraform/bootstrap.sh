#!/bin/bash
set -euo pipefail

echo "🔧 Bootstrapping LocalStack infrastructure..."

# Wait for LocalStack to be ready
echo "Waiting for LocalStack to be ready..."
timeout 60 bash -c 'until curl -s http://localhost:4566/_localstack/health | grep -q "\"s3\": \"available\""; do sleep 2; done'

# Initialize and apply Terraform
echo "Applying Terraform configuration..."
terraform init
terraform apply -auto-approve

echo "✅ Infrastructure bootstrapped successfully"

# Show created resources
echo ""
echo "📋 Created resources:"
echo "  S3 Bucket: $(terraform output -raw s3_bucket)"
echo "  SQS Queue: $(terraform output -raw sqs_queue_url)"
echo "  DynamoDB: $(terraform output -raw dynamodb_table)"