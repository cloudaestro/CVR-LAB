.PHONY: up down build test seed canary chaos dashboards clean lint scan help status check-deps registry-up cluster-up terraform-apply linkerd-install platform-install

CLUSTER_NAME := cvr-lab
NAMESPACE := cvr-lab
LOCAL_REGISTRY := localhost:5001

help: ## Show this help message
	@echo "CVR-LAB Connected Vehicle Reliability Lab"
	@echo ""
	@echo "Usage: make <target>"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-15s\033[0m %s\n", $$1, $$2}'

check-deps: ## Check required dependencies
	@echo "Checking dependencies..."
	@which docker > /dev/null || (echo "ERROR: docker not found" && exit 1)
	@which kind > /dev/null || (echo "ERROR: kind not found" && exit 1)
	@which kubectl > /dev/null || (echo "ERROR: kubectl not found" && exit 1)
	@which helm > /dev/null || (echo "ERROR: helm not found" && exit 1)
	@which terraform > /dev/null || (echo "ERROR: terraform not found" && exit 1)
	@echo "OK: All dependencies found"

registry-up: ## Start local container registry
	@if ! docker ps | grep -q "registry:2"; then \
		echo "Starting local registry..."; \
		docker run -d --restart=always -p 5001:5000 --name kind-registry registry:2; \
	else \
		echo "Local registry already running"; \
	fi

cluster-up: registry-up ## Create kind cluster with local registry
	@if ! kind get clusters | grep -q $(CLUSTER_NAME); then \
		echo "Creating kind cluster..."; \
		kind create cluster --config=infra/kind/cluster.yaml; \
		kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -; \
	else \
		echo "Cluster $(CLUSTER_NAME) already exists"; \
	fi

localstack-up: ## Start LocalStack services
	@echo "Starting LocalStack..."
	@docker run -d --name localstack-cvr \
		-p 4566:4566 \
		-e SERVICES=s3,sqs,dynamodb \
		-e DEBUG=1 \
		-v /var/run/docker.sock:/var/run/docker.sock \
		localstack/localstack:latest || echo "LocalStack already running"

terraform-apply: localstack-up ## Apply Terraform configuration
	@echo "Applying Terraform configuration..."
	@cd infra/terraform && terraform init && terraform apply -auto-approve

linkerd-install: ## Install Linkerd service mesh
	@echo "Installing Linkerd..."
	@if ! linkerd check --pre > /dev/null 2>&1; then \
		linkerd install --crds | kubectl apply -f -; \
		linkerd install | kubectl apply -f -; \
		linkerd check; \
		linkerd viz install | kubectl apply -f -; \
	else \
		echo "Linkerd already installed"; \
	fi

platform-install: ## Install platform components
	@echo "Installing platform components..."
	@helm repo add flagger https://flagger.app || true
	@helm repo add gatekeeper https://open-policy-agent.github.io/gatekeeper/charts || true
	@helm repo add chaos-mesh https://charts.chaos-mesh.org || true
	@helm repo add redpanda https://charts.redpanda.com || true
	@helm repo add prometheus-community https://prometheus-community.github.io/helm-charts || true
	@helm repo add grafana https://grafana.github.io/helm-charts || true
	@helm repo update
	@kubectl apply -f platform/linkerd/
	@kubectl wait --for=condition=Available --timeout=300s -n linkerd deployment/linkerd-destination
	@# Core services installed with Helm (no HelmChart CRDs required)
	@helm upgrade --install redpanda redpanda/redpanda -n redpanda --create-namespace \
		--version 5.8.8 -f platform/redpanda.values.yaml
	@helm upgrade --install prometheus prometheus-community/prometheus -n monitoring --create-namespace \
		--version 25.8.2 -f platform/monitoring.prometheus.values.yaml
	@helm upgrade --install grafana grafana/grafana -n monitoring --create-namespace \
		--version 7.3.7 -f platform/monitoring.grafana.values.yaml
	@helm upgrade --install gatekeeper open-policy-agent/gatekeeper -n gatekeeper-system --create-namespace \
		--version 3.15.1 -f platform/gatekeeper.values.yaml
	@helm upgrade --install chaos-mesh chaos-mesh/chaos-mesh -n chaos-mesh --create-namespace \
		--version 2.6.3 -f platform/chaos.values.yaml
	@# K8s native manifests
	@kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	@kubectl apply -f platform/mosquitto.yaml
	@kubectl apply -f platform/otel/collector.yaml
	@kubectl apply -f platform/flagger/loadtester.yaml
	@kubectl apply -f platform/gatekeeper/constraints.yaml

up: check-deps cluster-up terraform-apply linkerd-install platform-install ## Start entire lab environment
	@echo "CVR-LAB is ready!"
	@echo "Next steps:"
	@echo "  make seed     # Load test data"
	@echo "  make canary   # Test progressive delivery"
	@echo "  make chaos    # Run chaos experiments"

down: ## Tear down entire lab environment
	@echo "Tearing down CVR-LAB..."
	@kind delete cluster --name $(CLUSTER_NAME) || true
	@docker stop localstack-cvr kind-registry || true
	@docker rm localstack-cvr kind-registry || true
	@echo "OK: CVR-LAB torn down"

build: ## Build all application images
	@echo "Building telemetry-ingest..."
	@cd apps/telemetry-ingest && docker build -t $(LOCAL_REGISTRY)/telemetry-ingest:latest -t $(LOCAL_REGISTRY)/telemetry-ingest:v1 .
	@docker push $(LOCAL_REGISTRY)/telemetry-ingest:latest
	@docker push $(LOCAL_REGISTRY)/telemetry-ingest:v1
	@echo "Building trip-api..."
	@cd apps/trip-api && docker build -t $(LOCAL_REGISTRY)/trip-api:latest -t $(LOCAL_REGISTRY)/trip-api:v1 .
	@docker push $(LOCAL_REGISTRY)/trip-api:latest
	@docker push $(LOCAL_REGISTRY)/trip-api:v1

test: ## Run all tests
	@echo "Running Go tests..."
	@cd apps/telemetry-ingest && go test ./...
	@cd apps/trip-api && go test ./...

lint: ## Lint Go code
	@echo "Linting Go code..."
	@cd apps/telemetry-ingest && go fmt ./... && go vet ./...
	@cd apps/trip-api && go fmt ./... && go vet ./...

scan: ## Security scan with Trivy
	@echo "Scanning for vulnerabilities..."
	@trivy image $(LOCAL_REGISTRY)/telemetry-ingest:latest
	@trivy image $(LOCAL_REGISTRY)/trip-api:latest
	@trivy fs .

seed: ## Seed system with test data
	@echo "Seeding test data..."
	@kubectl apply -f examples/mqtt-publisher.yaml
	@echo "Publishing test messages to MQTT..."
	@kubectl wait --for=condition=Ready pod -l app=mqtt-publisher -n $(NAMESPACE) --timeout=60s
	@echo "OK: Test data seeded"

canary: ## Demonstrate progressive delivery
	@echo "Starting canary deployment..."
	@kubectl apply -f apps/trip-api/canary.yaml
	@echo "Watching canary progress (Ctrl+C to exit)..."
	@kubectl get events -n $(NAMESPACE) --watch --field-selector reason=Canary

chaos: ## Run chaos experiments
	@echo "Starting chaos experiment..."
	@kubectl apply -f platform/chaos/network-delay.yaml
	@echo "Watching for 60 seconds..."
	@sleep 60
	@echo "Cleaning up chaos experiment..."
	@kubectl delete -f platform/chaos/network-delay.yaml
	@echo "OK: Chaos experiment completed"

dashboards: ## Access monitoring dashboards
	@echo "Starting port forwards..."
	@kubectl port-forward -n monitoring svc/grafana 3000:80 &
	@kubectl port-forward -n monitoring svc/prometheus-server 9090:80 &
	@kubectl port-forward -n $(NAMESPACE) svc/redpanda-console 8080:8080 &
	@echo ""
	@echo "Dashboards available:"
	@echo "  Grafana:        http://localhost:3000 (admin/admin)"
	@echo "  Prometheus:     http://localhost:9090"
	@echo "  Redpanda Console: http://localhost:8080"
	@echo ""
	@echo "Press Ctrl+C to stop port forwards"

clean: ## Clean up built artifacts
	@docker image prune -f
	@go clean -cache -modcache

status: ## Show cluster and application status
	@echo "=== Cluster Status ==="
	@kubectl get nodes
	@echo ""
	@echo "=== Linkerd Status ==="
	@linkerd check --proxy
	@echo ""
	@echo "=== Applications ==="
	@kubectl get pods -n $(NAMESPACE)
	@echo ""
	@echo "=== Canary Status ==="
	@kubectl get canary -n $(NAMESPACE)

