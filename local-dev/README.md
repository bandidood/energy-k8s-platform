# Local Development Environment

Quick setup for testing the Energy K8s OT Platform on your local machine using **kind** (Kubernetes in Docker).

## 🚀 Quick Start

### Prerequisites

Install these tools first:

```bash
# Docker Desktop (Windows/Mac)
# Download from: https://docs.docker.com/get-docker/

# kubectl
choco install kubernetes-cli  # Windows
brew install kubectl          # macOS

# kind (Kubernetes in Docker)
choco install kind            # Windows
brew install kind             # macOS

# Helm
choco install kubernetes-helm # Windows
brew install helm             # macOS
```

### One-Command Setup

```bash
cd /c/Users/joh_l/energy-k8s-platform
./local-dev/setup-local-env.sh
```

This will:
1. ✅ Check prerequisites (docker, kubectl, kind, helm)
2. ✅ Create kind cluster with 3 nodes
3. ✅ Create namespaces (ot-control, dmz, monitoring, security)
4. ✅ Deploy network policies
5. ✅ Deploy sample OT workload
6. ✅ Install Prometheus + Grafana
7. ✅ Setup port forwarding helpers
8. ✅ Display next steps

**Setup time**: ~5 minutes

---

## 📊 Access Dashboards

### Grafana (Monitoring)

```bash
./local-dev/start-dashboard.sh
```

Then open: **http://localhost:3000**
- Username: `admin`
- Password: `admin`

---

## 🧪 Test Scripts

### 1. Supply Chain Validation

```bash
# Test image signing validation
./scripts/security/supply-chain-validation.sh ot-control

# Expected output:
# ✓ PASSED if images have label image.signed="true"
# ✗ FAILED if unsigned images detected
```

### 2. Vulnerability Scanning

```bash
# Scan for CVEs (requires Trivy installed)
./scripts/security/vuln-scan-and-patch.sh ot-control HIGH

# Install Trivy:
# Windows: choco install trivy
# macOS:   brew install trivy
```

### 3. KPI Monitoring

```bash
# Configure local endpoints
export PROMETHEUS_URL=http://localhost:9090
export ELASTICSEARCH_URL=http://localhost:9200

# Generate KPI report
./scripts/kpi-monitoring/security-kpis.sh
```

### 4. Incident Response Playbook

```bash
# Test incident response (dry-run)
./scripts/incident-response/ot-incident-playbook.sh \
  TEST-001 \
  unknown \
  ot-control

# Creates forensics archive in ./incident-forensics-TEST-001/
```

### 5. Observability Report

```bash
# Generate HTML observability report
./scripts/observability/correlated-observability.sh ot-control 1h full

# Opens report with correlation of logs, traces, metrics
```

---

## 🔍 Explore the Environment

### Check Cluster Status

```bash
# View all resources
kubectl get all -n ot-control

# Check network policies
kubectl get networkpolicies -A

# View nodes with labels
kubectl get nodes --show-labels

# Check pod security
kubectl get pod -n ot-control -o json | \
  jq '.items[].spec.securityContext'
```

### Test Network Isolation

```bash
# Get a pod name
POD=$(kubectl get pod -n ot-control -o jsonpath='{.items[0].metadata.name}')

# Test egress (should be blocked by NetworkPolicy)
kubectl exec -n ot-control $POD -- wget -O- https://google.com --timeout=2

# Expected: Connection timeout (NetworkPolicy blocks external access)
```

### View Prometheus Metrics

```bash
# Port forward Prometheus
kubectl port-forward -n monitoring svc/kube-prometheus-kube-prome-prometheus 9090:9090 &

# Open: http://localhost:9090
# Query: sum(kube_pod_info{namespace="ot-control"})
```

---

## 🛠️ Development Workflow

### Deploy Your Own Workload

1. **Create deployment**:

```yaml
# my-app.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: my-ot-app
  namespace: ot-control
  labels:
    app: my-app
    image.signed: "true"  # Required for supply chain validation
spec:
  replicas: 1
  selector:
    matchLabels:
      app: my-app
  template:
    metadata:
      labels:
        app: my-app
        image.signed: "true"
      annotations:
        sbom.format: "spdx"
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
      containers:
      - name: app
        image: your-image:latest
        securityContext:
          allowPrivilegeEscalation: false
          readOnlyRootFilesystem: true
          capabilities:
            drop: ["ALL"]
```

2. **Deploy**:

```bash
kubectl apply -f my-app.yaml
```

3. **Validate**:

```bash
# Check supply chain compliance
./scripts/security/supply-chain-validation.sh ot-control

# Scan for vulnerabilities
./scripts/security/vuln-scan-and-patch.sh ot-control HIGH
```

---

## 🧹 Cleanup

### Delete Cluster

```bash
kind delete cluster --name energy-ot-local
```

### Delete All Resources

```bash
kubectl delete namespace ot-control dmz monitoring security
```

---

## ⚙️ Configuration

### Cluster Config

Edit `kind-cluster-config.yaml` to customize:
- Number of worker nodes
- Pod/Service subnets
- Node labels
- Port mappings

### Monitoring Config

Modify Prometheus/Grafana settings in `setup-local-env.sh`:
```bash
helm upgrade --install kube-prometheus ... \
  --set prometheus.prometheusSpec.retention=7d \
  --set grafana.adminPassword=mysecretpass
```

---

## 🐛 Troubleshooting

### Cluster Won't Start

```bash
# Check Docker is running
docker ps

# Restart Docker Desktop
# Try again:
kind create cluster --config local-dev/kind-cluster-config.yaml
```

### Pods Stuck in Pending

```bash
# Check node resources
kubectl describe nodes

# Check events
kubectl get events -n ot-control --sort-by='.lastTimestamp'

# Logs
kubectl logs -n ot-control <pod-name>
```

### Network Policy Blocking Everything

```bash
# Temporarily disable NetworkPolicy
kubectl delete networkpolicy -n ot-control default-deny-ingress

# Re-enable after testing
kubectl apply -f network-policies/ot-default-deny.yaml
```

### Monitoring Not Working

```bash
# Check Prometheus pods
kubectl get pods -n monitoring

# View logs
kubectl logs -n monitoring -l app.kubernetes.io/name=prometheus

# Reinstall
helm uninstall kube-prometheus -n monitoring
./local-dev/setup-local-env.sh
```

---

## 📚 What's Simulated vs Production

| Feature | Local (kind) | Production |
|---------|--------------|------------|
| **Cluster Count** | 1 (labeled) | 3 separate clusters |
| **Air-Gap** | ❌ Simulated | ✅ Physical isolation |
| **HSM** | ❌ Mock | ✅ Hardware Security Module |
| **Cosign** | ⚠️ Label-based | ✅ Cryptographic signing |
| **OPC-UA Gateway** | ❌ Not deployed | ✅ Real PLC integration |
| **Cilium** | ❌ kind CNI | ✅ eBPF networking |
| **Istio** | ❌ Not installed | ✅ mTLS service mesh |
| **Falco** | ❌ Not installed | ✅ Runtime security |

**Local env is for**:
- ✅ Testing scripts
- ✅ Validating YAML configs
- ✅ Learning K8s concepts
- ✅ Development iteration

**NOT for**:
- ❌ Production workloads
- ❌ Security validation
- ❌ Performance testing
- ❌ Compliance certification

---

## 🎓 Learning Resources

- **Kubernetes Basics**: https://kubernetes.io/docs/tutorials/
- **kind Documentation**: https://kind.sigs.k8s.io/
- **Network Policies**: https://kubernetes.io/docs/concepts/services-networking/network-policies/
- **Security Context**: https://kubernetes.io/docs/tasks/configure-pod-container/security-context/

---

## 📞 Support

Issues with local setup? Check:
1. Docker is running
2. kind installed correctly: `kind version`
3. kubectl configured: `kubectl version`
4. GitHub issues: https://github.com/bandidood/energy-k8s-platform/issues

---

**Happy Testing! 🚀**
