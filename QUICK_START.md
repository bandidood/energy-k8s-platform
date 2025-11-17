# 🚀 Quick Start Guide

## Choose Your Path

### 🧪 Local Testing (5 minutes)

Perfect for learning, testing scripts, and development.

**Prerequisites**: Docker Desktop + kubectl + kind + helm

```bash
# Clone repository
git clone https://github.com/bandidood/energy-k8s-platform.git
cd energy-k8s-platform

# One-command setup
./local-dev/setup-local-env.sh

# Access Grafana
./local-dev/start-dashboard.sh
# Open: http://localhost:3000 (admin/admin)
```

**What you get**:
- ✅ kind cluster with 3 nodes
- ✅ Namespaces: ot-control, dmz, monitoring, security
- ✅ Sample OT workload
- ✅ Prometheus + Grafana
- ✅ NetworkPolicies
- ✅ All scripts testable

**Read more**: `local-dev/README.md`

---

### 🏭 Production Deployment (Weeks)

For actual OT environments with physical infrastructure.

**Prerequisites**:
- 3 Kubernetes clusters (OT, IT, Admin)
- HSM hardware
- Physical network segmentation (VLANs)
- Air-gapped infrastructure

**Steps**:
1. Read `docs/DEPLOYMENT_PHASES.md`
2. Phase 0: Network audit & isolation
3. Phase 1: Control plane + Vault + HSM
4. Phase 2: Cilium + NetworkPolicies + Gatekeeper
5. Phase 3: Istio + Falco + Gateway
6. Phase 4: Red Team + DR + Cutover

**Timeline**: 4-8 weeks depending on infrastructure readiness

---

## Test Automation Scripts

### Supply Chain Validation
```bash
./scripts/security/supply-chain-validation.sh ot-control
```

### Vulnerability Scanning
```bash
./scripts/security/vuln-scan-and-patch.sh ot-control HIGH
```

### Security KPIs
```bash
./scripts/kpi-monitoring/security-kpis.sh
```

### Incident Response
```bash
./scripts/incident-response/ot-incident-playbook.sh \
  TEST-001 unknown ot-control
```

### Observability
```bash
./scripts/observability/correlated-observability.sh ot-control 1h full
```

---

## 📚 Documentation

- **README.md**: Architecture overview
- **WARP.md**: Operational guide (AI-friendly)
- **PROJECT_SUMMARY.md**: Deliverables checklist
- **local-dev/README.md**: Local setup guide
- **scripts/README.md**: Scripts documentation
- **docs/DEPLOYMENT_PHASES.md**: Production deployment

---

## 🎯 Quick Commands

```bash
# View all namespaces
kubectl get namespaces

# Check OT workloads
kubectl get all -n ot-control

# View network policies
kubectl get networkpolicies -A

# Access Grafana
./local-dev/start-dashboard.sh

# Cleanup
kind delete cluster --name energy-ot-local
```

---

**Need help?** Check documentation or open an issue!
