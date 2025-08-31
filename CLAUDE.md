# CVR-LAB Claude Code Instructions

## Project Overview
Connected-Vehicle Reliability Lab-in-a-Box: Local Kubernetes platform demonstrating enterprise reliability patterns for vehicle telemetry systems.

## Common Commands

### Development Workflow
```bash
# Start the entire lab environment
make up

# Seed with test data
make seed

# Test progressive delivery
make canary

# Run chaos experiments
make chaos

# Access dashboards
make dashboards

# Tear down everything
make down
```

### Build & Test
```bash
# Build all services
make build

# Run tests
make test

# Lint Go code
make lint

# Check security
make scan
```

### Debugging
```bash
# Check cluster status
kubectl get nodes
kubectl get pods -A

# Linkerd status
linkerd check

# Flagger events
kubectl get events -n cvr-lab --sort-by='.lastTimestamp'

# Chaos experiments
kubectl get networkchaos -n cvr-lab
```

## Branching & Commits

### Branch Naming
- `feat/feature-name` - New features
- `fix/bug-description` - Bug fixes
- `chore/task-description` - Maintenance tasks
- `ops/infrastructure-change` - Platform/ops changes

### Commit Style
Use conventional commits:
- `feat: add telemetry ingestion service`
- `ops: configure Linkerd service mesh`
- `fix: resolve canary rollback timing`
- `chore: update dependencies`

Keep commits small and atomic. Each commit should be deployable.

## Code Style

### Go Services
- Use structured logging (slog)
- Include health check endpoints (/healthz, /readyz)
- Set resource requests/limits in K8s manifests
- Non-root container users
- Distroless base images

### Kubernetes Manifests
- Always specify resource requests/limits
- Use imagePullPolicy: IfNotPresent for local images
- Include liveness/readiness probes
- Namespace everything to `cvr-lab`

### Terraform
- Pin provider versions
- Use local state (no remote backend)
- Idempotent resources with proper lifecycle management

## Testing & Quality

### Local Testing
```bash
# Test individual services
cd apps/telemetry-ingest && go test ./...
cd apps/trip-api && go test ./...

# Integration tests
make test-integration

# Security scan
make scan
```

### Validation Commands
```bash
# Verify mTLS is working
linkerd edges -n cvr-lab

# Check policy enforcement
kubectl apply -f examples/bad-deployment.yaml  # should fail

# Verify observability
curl -s http://localhost:3000/api/health  # Grafana
```

## IMPORTANT Rules

### Idempotency
- All `make` targets must be idempotent
- Scripts should check existing state before creating resources
- Use `kubectl apply` not `kubectl create`
- Terraform should handle existing resources gracefully

### Resource Management
- Single-node kind cluster design
- Minimal resource requests: 100m CPU, 128Mi memory
- No resource-intensive workloads
- Prefer efficient tools (Redpanda over Kafka, etc.)

### Security Defaults
- All containers run as non-root
- No :latest tags in production manifests
- Local registry only for custom images
- Gatekeeper policies enforce security baselines

### Small Diffs
- Create one component at a time
- Test each component before moving to next
- Commit frequently with descriptive messages
- Show what's being created before large file operations

## Troubleshooting

### Common Issues
- **kind cluster creation fails**: Check Docker is running
- **Images not found**: Verify local registry is configured
- **Linkerd install fails**: Ensure cluster has sufficient resources
- **Services not injected**: Check linkerd.io/inject annotation

### Clean Recovery
```bash
# Full reset
make down
docker system prune -f
make up
```

### Getting Help
- Check pod logs: `kubectl logs -n cvr-lab <pod-name>`
- Describe resources: `kubectl describe <resource> -n cvr-lab`
- Linkerd debug: `linkerd check --proxy`