# Development Guide - Energy K8s Platform

Comprehensive guide for developers working on the Energy Sector Kubernetes OT Automation Platform.

## Table of Contents

1. [Architecture Overview](#architecture-overview)
2. [Getting Started](#getting-started)
3. [Component Development](#component-development)
4. [Testing](#testing)
5. [Deployment](#deployment)
6. [Security Guidelines](#security-guidelines)
7. [Troubleshooting](#troubleshooting)

---

## Architecture Overview

### Platform Components

```
┌─────────────────────────────────────────────────────────────┐
│                   Energy K8s Platform                        │
├─────────────────────────────────────────────────────────────┤
│                                                              │
│  ┌──────────────┐  ┌──────────────┐  ┌─────────────────┐   │
│  │ OT Cluster   │  │ IT Cluster   │  │ Admin Cluster   │   │
│  │ (Air-gapped) │  │ (DMZ)        │  │ (Management)    │   │
│  └──────┬───────┘  └──────┬───────┘  └────────┬────────┘   │
│         │                  │                   │             │
│  ┌──────▼──────────────────▼───────────────────▼────────┐   │
│  │          OPC-UA/Modbus Protocol Gateway             │   │
│  │  - OPC-UA Server (port 4840)                        │   │
│  │  - Modbus TCP Server (port 502)                     │   │
│  │  - Security Layer (IP filter, rate limit)           │   │
│  │  - Monitoring (Prometheus metrics)                  │   │
│  └─────────────────────────────────────────────────────┘   │
│                                                              │
│  ┌─────────────────────────────────────────────────────┐   │
│  │              Security Stack                         │   │
│  │  - Cilium (eBPF networking)                         │   │
│  │  - Falco (Runtime security)                         │   │
│  │  - Gatekeeper (Admission control)                   │   │
│  │  - Istio (Service mesh with mTLS)                   │   │
│  │  - Vault (Secrets management with HSM)              │   │
│  └─────────────────────────────────────────────────────┘   │
│                                                              │
│  ┌─────────────────────────────────────────────────────┐   │
│  │            Observability Stack                      │   │
│  │  - Prometheus (Metrics)                             │   │
│  │  - Grafana (Dashboards)                             │   │
│  │  - Elasticsearch (Logs, SIEM)                       │   │
│  │  - Jaeger (Distributed tracing)                     │   │
│  └─────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────┘
```

### Technology Stack

| Layer | Technology | Version |
|-------|-----------|---------|
| Container Runtime | containerd | 1.7+ |
| Orchestration | Kubernetes | 1.28+ |
| Networking | Cilium | 1.14+ |
| Service Mesh | Istio | 1.20+ |
| Secrets | HashiCorp Vault | 1.15+ |
| Monitoring | Prometheus | 2.48+ |
| Visualization | Grafana | 10.2+ |
| Runtime Security | Falco | 0.36+ |
| Admission Control | OPA Gatekeeper | 3.14+ |

---

## Getting Started

### Prerequisites

**Required:**
- Docker 24.0+
- kubectl 1.28+
- Helm 3.12+
- Python 3.11+
- Git 2.40+

**Optional:**
- kind 0.20+ (for local development)
- cosign 2.0+ (for image signing)
- trivy 0.48+ (for vulnerability scanning)

### Clone Repository

```bash
git clone https://github.com/bandidood/energy-k8s-platform.git
cd energy-k8s-platform
```

### Local Development Setup

#### Option 1: Quick Start with kind

```bash
cd local-dev
./setup-local-env.sh
```

This will:
1. Create a kind cluster
2. Install basic networking
3. Deploy sample workloads
4. Set up Prometheus/Grafana

#### Option 2: Manual Setup

```bash
# Create kind cluster
kind create cluster --config local-dev/kind-config.yaml --name energy-ot

# Apply base configurations
kubectl apply -f network-policies/
kubectl apply -f security/rbac/

# Deploy monitoring stack
kubectl apply -f monitoring/prometheus/

# Deploy gateway
cd gateway/opcua
docker build -t localhost:5000/opcua-gateway:dev .
docker push localhost:5000/opcua-gateway:dev

kubectl apply -f gateway-deployment.yaml
```

---

## Component Development

### OPC-UA/Modbus Gateway

#### Directory Structure

```
gateway/opcua/
├── gateway.py           # Main application
├── config.yaml          # Configuration
├── requirements.txt     # Python dependencies
├── Dockerfile           # Container image
├── test_gateway.py      # Unit tests
└── README.md            # Documentation
```

#### Local Development

```bash
cd gateway/opcua

# Create virtual environment
python3 -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate

# Install dependencies
pip install -r requirements.txt

# Run gateway locally
python gateway.py

# In another terminal, test connectivity
python -c "from opcua import Client; c = Client('opc.tcp://localhost:4840'); c.connect(); print('Connected!'); c.disconnect()"
```

#### Configuration

Edit `config.yaml` to customize:

```yaml
server:
  opcua_port: 4840      # OPC-UA server port
  modbus_port: 502      # Modbus TCP port
  read_only: true       # Safety mode

security:
  allowed_ips:
    - "127.0.0.1/32"    # Localhost for development
    - "10.0.0.0/8"      # Internal networks

  rate_limit:
    requests_per_minute: 1000  # Higher for dev

logging:
  level: "DEBUG"        # Verbose logging for dev
```

#### Testing

```bash
# Run unit tests
pytest test_gateway.py -v

# Run with coverage
pytest test_gateway.py --cov=gateway --cov-report=html

# View coverage report
open htmlcov/index.html
```

#### Building Container Image

```bash
# Build image
docker build -t opcua-gateway:dev .

# Scan for vulnerabilities
trivy image opcua-gateway:dev

# Run container locally
docker run -p 4840:4840 -p 502:502 -p 8080:8080 \
  -v $(pwd)/config.yaml:/app/config.yaml \
  opcua-gateway:dev

# Test health endpoint
curl http://localhost:8080/health
```

### Adding New OPC-UA Nodes

Edit `config.yaml`:

```yaml
opcua:
  nodes:
    - id: "NewSensor"
      type: "Double"      # Options: Double, Float, Int32, Boolean, String
      writable: false
      initial_value: 0.0
```

Restart gateway to apply changes.

### Adding Modbus Registers

Edit `config.yaml`:

```yaml
modbus:
  holding_registers:
    10: 12345          # Register address 10 = value 12345

  coil_registers:
    5: true            # Coil address 5 = true
```

---

## Testing

### Unit Tests

```bash
# Gateway tests
cd gateway/opcua
pytest test_gateway.py -v

# Script tests (if available)
cd scripts
pytest test_*.py -v
```

### Integration Tests

```bash
# Deploy to kind cluster
kind load docker-image opcua-gateway:dev --name energy-ot

kubectl apply -f gateway/opcua/gateway-deployment.yaml

# Wait for ready
kubectl wait --for=condition=ready pod -l app=ot-gateway -n ot-system --timeout=60s

# Test OPC-UA connectivity
kubectl run -it --rm opcua-client --image=python:3.11 --restart=Never -- \
  bash -c "pip install opcua && python -c \"from opcua import Client; c=Client('opc.tcp://ot-gateway.ot-system:4840'); c.connect(); print('Success'); c.disconnect()\""

# Test Modbus connectivity
kubectl run -it --rm modbus-client --image=python:3.11 --restart=Never -- \
  bash -c "pip install pymodbus && python -c \"from pymodbus.client import ModbusTcpClient; c=ModbusTcpClient('ot-gateway.ot-system', 502); print('Connected' if c.connect() else 'Failed'); c.close()\""
```

### Load Testing

```bash
# Install locust
pip install locust

# Create loadtest.py
cat > loadtest.py <<'EOF'
from locust import User, task, between
from opcua import Client

class OPCUAUser(User):
    wait_time = between(1, 2)

    def on_start(self):
        self.client = Client("opc.tcp://localhost:4840")
        self.client.connect()

    @task
    def read_temperature(self):
        root = self.client.get_root_node()
        obj = self.client.get_objects_node()
        temp = obj.get_child(["2:GatewayData", "2:Temperature"])
        temp.get_value()

    def on_stop(self):
        self.client.disconnect()
EOF

# Run load test
locust -f loadtest.py --host=opc.tcp://localhost:4840 --users 100 --spawn-rate 10
```

### Security Testing

```bash
# Scan dependencies for vulnerabilities
pip-audit

# SAST scanning
semgrep --config=auto gateway/opcua/

# Container scanning
trivy image opcua-gateway:dev --severity HIGH,CRITICAL

# CIS Kubernetes benchmark
kube-bench run --targets node,policies
```

---

## Deployment

### Helm Deployment

#### Development Environment

```bash
helm install ot-gateway ./helm/ot-gateway \
  --namespace ot-dev \
  --create-namespace \
  --set replicaCount=1 \
  --set image.tag=dev \
  --set gateway.config.logging.level=DEBUG \
  --set persistence.enabled=false \
  --set tls.enabled=false
```

#### Staging Environment

```bash
helm install ot-gateway ./helm/ot-gateway \
  --namespace ot-staging \
  --create-namespace \
  --values helm/ot-gateway/values-staging.yaml
```

Create `values-staging.yaml`:

```yaml
replicaCount: 2

image:
  tag: "v1.0.0-rc1"

resources:
  limits:
    cpu: 500m
    memory: 512Mi

tls:
  enabled: true
  certManager:
    enabled: true

serviceMonitor:
  enabled: true
```

#### Production Environment

```bash
helm install ot-gateway ./helm/ot-gateway \
  --namespace ot-system \
  --create-namespace \
  --values helm/ot-gateway/values-production.yaml
```

Create `values-production.yaml`:

```yaml
replicaCount: 5

image:
  repository: registry.internal/opcua-gateway
  tag: "v1.2.0"

resources:
  limits:
    cpu: 1000m
    memory: 1Gi
  requests:
    cpu: 500m
    memory: 512Mi

gateway:
  config:
    logging:
      level: "INFO"
    security:
      rate_limit:
        requests_per_minute: 200

persistence:
  enabled: true
  size: 10Gi

tls:
  enabled: true
  certManager:
    enabled: true
    issuer: "ca-issuer"

networkPolicy:
  enabled: true

serviceMonitor:
  enabled: true

istio:
  enabled: true
  mtls:
    mode: STRICT

podDisruptionBudget:
  enabled: true
  minAvailable: 3
```

### CI/CD Pipeline

The platform includes GitHub Actions workflow: `.github/workflows/ci.yaml`

**Pipeline Stages:**

1. **Security Scanning**
   - Trivy vulnerability scan
   - Semgrep SAST
   - Secret detection

2. **Build**
   - Docker image build
   - SBOM generation
   - Cosign signing

3. **Test**
   - Unit tests
   - Integration tests
   - Security tests

4. **Deploy**
   - Staging deployment
   - Smoke tests
   - Production approval
   - Blue-green deployment

---

## Security Guidelines

### Code Security

1. **Input Validation**: Always validate external inputs
2. **No Hardcoded Secrets**: Use environment variables or Vault
3. **Principle of Least Privilege**: Minimal permissions
4. **Secure Defaults**: Read-only mode, rate limiting enabled

### Container Security

```dockerfile
# Good practices in Dockerfile
FROM python:3.11-slim  # Minimal base image

# Non-root user
RUN useradd -r -g gateway gateway
USER gateway

# Read-only filesystem
VOLUME ["/var/log"]

# Health checks
HEALTHCHECK CMD curl -f http://localhost:8080/healthz
```

### Kubernetes Security

```yaml
# Security context
securityContext:
  runAsNonRoot: true
  runAsUser: 1000
  readOnlyRootFilesystem: true
  allowPrivilegeEscalation: false
  capabilities:
    drop:
      - ALL
```

### Secret Management

```bash
# Create secret from Vault
vault kv get -field=api_key secret/gateway/api_key | \
  kubectl create secret generic gateway-secrets \
    --from-file=api-key=/dev/stdin \
    --namespace ot-system

# Reference in pod
envFrom:
  - secretRef:
      name: gateway-secrets
```

---

## Troubleshooting

### Gateway Won't Start

**Symptom**: Pod stuck in CrashLoopBackOff

**Debug:**

```bash
# View logs
kubectl logs -n ot-system -l app=ot-gateway --tail=100

# Check events
kubectl get events -n ot-system --sort-by='.lastTimestamp'

# Describe pod
kubectl describe pod -n ot-system <pod-name>
```

**Common Issues:**

1. **Config error**: Check ConfigMap
   ```bash
   kubectl get cm -n ot-system ot-gateway-config -o yaml
   ```

2. **Port conflict**: Ensure ports are available
   ```bash
   kubectl get svc -n ot-system
   ```

3. **Missing TLS certs**: Check secret
   ```bash
   kubectl get secret -n ot-system ot-gateway-tls
   ```

### High Memory Usage

**Debug:**

```bash
# Check resource usage
kubectl top pod -n ot-system

# View detailed metrics
kubectl exec -n ot-system <pod-name> -- ps aux
```

**Solution**: Increase memory limits in Helm values

```yaml
resources:
  limits:
    memory: 1Gi
```

### Connection Timeouts

**Debug:**

```bash
# Test connectivity
kubectl run -it --rm debug --image=nicolaka/netshoot --restart=Never -- \
  curl -v http://ot-gateway.ot-system:8080/health

# Check NetworkPolicy
kubectl get networkpolicy -n ot-system

# Verify service endpoints
kubectl get endpoints -n ot-system
```

### Certificate Errors

**Debug:**

```bash
# Check certificate status
kubectl get certificate -n ot-system

# View certificate details
kubectl describe certificate ot-gateway-tls -n ot-system

# Check cert-manager logs
kubectl logs -n cert-manager -l app=cert-manager
```

---

## Contributing

### Workflow

1. **Fork** the repository
2. **Create branch**: `git checkout -b feature/amazing-feature`
3. **Make changes**: Follow coding standards
4. **Test**: Run unit and integration tests
5. **Commit**: `git commit -m "feat: add amazing feature"`
6. **Push**: `git push origin feature/amazing-feature`
7. **PR**: Create Pull Request with description

### Commit Message Convention

Follow [Conventional Commits](https://www.conventionalcommits.org/):

- `feat:` New feature
- `fix:` Bug fix
- `docs:` Documentation changes
- `test:` Adding tests
- `refactor:` Code refactoring
- `perf:` Performance improvements
- `ci:` CI/CD changes

### Code Style

**Python:**
- Follow PEP 8
- Use type hints
- Docstrings for all functions
- Max line length: 120

```bash
# Format code
black gateway/opcua/

# Lint
flake8 gateway/opcua/

# Type check
mypy gateway/opcua/
```

**YAML:**
- 2-space indentation
- Comments for complex sections

---

## Additional Resources

- [Kubernetes Documentation](https://kubernetes.io/docs/)
- [OPC-UA Specification](https://opcfoundation.org/)
- [Modbus Protocol](https://www.modbus.org/)
- [IEC 62443 Standard](https://www.isa.org/standards-and-publications/isa-standards/isa-iec-62443-series-of-standards)
- [NERC CIP](https://www.nerc.com/pa/Stand/Pages/CIPStandards.aspx)

## License

Copyright 2025 Energy K8s Platform. Licensed under MIT License.
