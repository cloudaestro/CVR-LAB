# Connected-Vehicle Reliability Lab-in-a-Box

A complete local Kubernetes platform demonstrating enterprise reliability patterns for connected vehicle systems. Runs entirely on your laptop with no cloud dependencies.

## 🚀 Quick Start (10 minutes)

### Prerequisites
- Docker Desktop running
- [kind](https://kind.sigs.k8s.io/docs/user/quick-start/#installation)
- [kubectl](https://kubernetes.io/docs/tasks/tools/)
- [helm](https://helm.sh/docs/intro/install/)
- [linkerd CLI](https://linkerd.io/getting-started/#step-1-install-the-cli)
- [terraform](https://www.terraform.io/downloads)

### Demo Walkthrough

```bash
# 1. Start the entire lab (2-3 minutes)
make up

# 2. Seed with test vehicle telemetry data (30 seconds)
make seed

# 3. Build and deploy applications (1 minute)
make build
kubectl apply -f apps/

# 4. Test progressive delivery with canary deployment (2 minutes)
make canary

# 5. Run chaos experiments (2 minutes)
make chaos

# 6. Access monitoring dashboards (30 seconds)
make dashboards
```

## 🎯 What This Demonstrates

### Core Platform Features
- **Local Kubernetes**: kind cluster with local container registry
- **Service Mesh**: Linkerd with automatic mTLS and traffic management
- **Progressive Delivery**: Flagger canary deployments with success rate/latency gates
- **Policy Enforcement**: OPA Gatekeeper preventing insecure configurations
- **Chaos Engineering**: Chaos Mesh network experiments triggering rollbacks
- **Observability**: OpenTelemetry → Prometheus → Grafana SLO dashboards

### Connected Vehicle Use Case
- **MQTT Telemetry**: Eclipse Mosquitto receiving vehicle location/speed/battery data
- **Stream Processing**: Redpanda (Kafka-compatible) for real-time data pipelines  
- **API Services**: Go microservices aggregating trips from telemetry streams
- **Cloud Integration**: LocalStack (S3/SQS/DynamoDB) managed by Terraform

## 🔍 Key Demonstrations

### 1. Zero-Trust Security
```bash
# Verify mTLS between services
linkerd edges -n cvr-lab

# Test policy violations (should be rejected)
kubectl apply -f examples/bad-deployment.yaml
```

### 2. Progressive Delivery
```bash
# Deploy v2 with potential issues
kubectl set image deployment/trip-api trip-api=localhost:5001/trip-api:v2 -n cvr-lab

# Watch Flagger analyze and potentially rollback
kubectl get events -n cvr-lab --watch --field-selector reason=Canary
```

### 3. Chaos Engineering
```bash
# Apply network chaos
kubectl apply -f platform/chaos/network-delay.yaml

# Observe degraded performance in Grafana
# Watch Flagger detect issues and rollback
```

## 📊 Monitoring Access

After running `make dashboards`:
- **Grafana**: http://localhost:3000 (admin/admin)
- **Prometheus**: http://localhost:9090
- **Redpanda Console**: http://localhost:8080
- **Chaos Mesh**: http://localhost:30000
- **Linkerd Viz**: `linkerd viz dashboard`

## 🛠 Development

### Building Applications
```bash
# Build service images
cd apps/telemetry-ingest && docker build -t localhost:5001/telemetry-ingest:latest .
cd apps/trip-api && docker build -t localhost:5001/trip-api:latest .

# Push to local registry
make build
```

### Testing
```bash
# Run unit tests
make test

# Test MQTT → Kafka flow
kubectl logs -n cvr-lab -l app=telemetry-ingest -f

# Test API endpoints
kubectl port-forward -n cvr-lab svc/trip-api 8080:8080
curl http://localhost:8080/trips
```

### Chaos Experiments
```bash
# Apply various chaos scenarios
kubectl apply -f platform/chaos/network-delay.yaml    # Add 200ms latency
kubectl apply -f platform/chaos/packet-loss.yaml      # 5% packet loss

# Clean up
kubectl delete networkchaos --all -n cvr-lab
```

## 🔧 Troubleshooting

### Common Issues

**Cluster creation fails**
```bash
# Check Docker is running
docker ps

# Clean up and retry
make down && make up
```

**Images not found**
```bash
# Verify local registry
docker ps | grep registry

# Rebuild and push
make build
```

**Linkerd issues**
```bash
# Check installation
linkerd check

# Verify proxy injection
kubectl get pods -n cvr-lab -o wide
```

**Policy violations**
```bash
# Check Gatekeeper status
kubectl get constraints

# View violations
kubectl describe k8srequiredresources must-have-resources
```

### Logs and Debugging
```bash
# Application logs
kubectl logs -n cvr-lab -l app=trip-api

# Flagger controller logs
kubectl logs -n flagger-system -l app.kubernetes.io/name=flagger

# Chaos Mesh logs
kubectl logs -n chaos-mesh -l app.kubernetes.io/name=chaos-mesh
```

## 🧹 Cleanup

```bash
# Tear down everything
make down

# Clean Docker images
docker system prune -f
```

## 📁 Repository Structure

```
.
├─ infra/
│  ├─ terraform/           # LocalStack S3/SQS/DynamoDB
│  └─ kind/cluster.yaml    # Local Kubernetes cluster
├─ platform/
│  ├─ linkerd/             # Service mesh installation
│  ├─ flagger/             # Progressive delivery
│  ├─ gatekeeper/          # Policy enforcement
│  ├─ chaos/               # Chaos engineering
│  └─ otel/                # Observability collection
├─ apps/
│  ├─ telemetry-ingest/    # MQTT→Kafka bridge
│  └─ trip-api/            # Trip aggregation API
├─ ops/dashboards/         # Grafana dashboards
├─ examples/               # Test data and policy violations
└─ .github/workflows/      # CI with security scanning
```

## 🎓 Learning Outcomes

By completing this lab, you'll understand:
- Modern Kubernetes platform engineering patterns
- Service mesh security and observability
- Progressive delivery and canary analysis
- Policy-as-code for compliance and security
- Chaos engineering for resilience testing
- End-to-end observability with OpenTelemetry
- GitOps and secure CI/CD practices

Perfect for platform engineers, SREs, and developers building reliable distributed systems for connected vehicles or IoT workloads.