# Energy Sector - Kubernetes OT Automation Platform

[![Security](https://img.shields.io/badge/security-IEC_62443-blue.svg)](https://www.iec.ch/cyber-security)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![Kubernetes](https://img.shields.io/badge/kubernetes-1.28+-blue.svg)](https://kubernetes.io/)

Enterprise-grade Kubernetes platform for industrial automation in the energy sector, implementing defense-in-depth security controls, air-gapped OT operations, and zero-trust architecture.

## 📋 Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Security Features](#security-features)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Deployment Phases](#deployment-phases)
- [Components](#components)
- [Validation Checklist](#validation-checklist)
- [Operations](#operations)
- [Contributing](#contributing)

## 🎯 Overview

This platform provides a secure, scalable Kubernetes infrastructure for operational technology (OT) environments in the energy sector. It bridges the gap between traditional SCADA/PLC systems and modern cloud-native architectures while maintaining strict security isolation.

### Key Features

- **Air-Gapped OT Cluster**: Zero external connectivity for critical control systems
- **Defense in Depth**: Multiple layers of security controls (network, runtime, supply chain)
- **Zero Trust Architecture**: mTLS everywhere, default-deny policies, minimal RBAC
- **Industrial Protocols**: Native support for OPC-UA, Modbus TCP/RTU, DNP3
- **Supply Chain Security**: Image signing (cosign), SBOM validation, SLSA compliance
- **Real-Time Monitoring**: Prometheus/Grafana with OT-specific metrics and alerting
- **Compliance Ready**: IEC 62443, NERC CIP, NIST Cybersecurity Framework

## 🏗️ Architecture

### Logical Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                         Management Zone                          │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐       │
│  │ Bastion  │  │   Vault  │  │   SIEM   │  │  Admin   │       │
│  │          │  │   +HSM   │  │          │  │ Cluster  │       │
│  └──────────┘  └──────────┘  └──────────┘  └──────────┘       │
└─────────────────────────────────────────────────────────────────┘
                              ▲
                              │ Controlled Access
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                            DMZ Zone                              │
│  ┌───────────────────────────────────────────────────┐          │
│  │  OPC-UA/Modbus Gateway (Protocol Translation)    │          │
│  │  • Rate limiting  • IP filtering  • mTLS         │          │
│  └───────────────────────────────────────────────────┘          │
└─────────────────────────────────────────────────────────────────┘
                    ▲                       ▲
                    │                       │
         ┌──────────┴─────────┐   ┌────────┴─────────┐
         │                    │   │                   │
┌────────▼───────┐  ┌─────────▼───▼────────┐  ┌──────▼──────────┐
│   OT Cluster   │  │    IT Cluster        │  │  PLC/RTU/SCADA  │
│  (Air-Gapped)  │  │  (Support Services)  │  │    Network      │
│                │  │                      │  │  (10.0.5.0/24)  │
│ • Control Apps │  │ • UI/Portal          │  └─────────────────┘
│ • SCADA Server │  │ • Analytics          │
│ • mTLS Mesh    │  │ • Reporting          │
└────────────────┘  └──────────────────────┘
```

### Cluster Topology

- **OT Cluster** (Air-gapped, deterministic latency)
  - Control plane: 3 HA masters
  - Workers: 5 nodes (dedicated OT workloads)
  - No Internet access, internal registry only
  
- **IT Cluster** (Support services)
  - Control plane: 3 HA masters
  - Workers: 3 nodes
  - Limited external access via proxy
  
- **Admin Cluster** (Management, CI/CD)
  - Control plane: 3 HA masters
  - Workers: 3 nodes
  - Controlled external access for CI/CD

### Network Zones

| Zone | VLAN | Purpose | Internet Access |
|------|------|---------|-----------------|
| OT | 10.0.10.0/24 | Critical control systems | ❌ None |
| DMZ | 10.0.15.0/24 | Protocol gateway | ❌ None |
| IT | 10.0.20.0/24 | Support services | ⚠️ Proxy only |
| Management | 10.0.30.0/24 | Admin, CI/CD, SIEM | ⚠️ Controlled |
| PLC/RTU | 10.0.5.0/24 | Industrial devices | ❌ None |

## 🔒 Security Features

### Defense Layers

1. **Network Security**
   - Cilium eBPF-based microsegmentation
   - Default-deny NetworkPolicies
   - L7 HTTP/gRPC filtering
   - IPsec encryption in transit
   - Industrial NIDS (Zeek/Suricata)

2. **Runtime Security**
   - Falco with OT-specific detection rules
   - eBPF-based anomaly detection
   - Container breakout protection
   - Process whitelisting

3. **Supply Chain Security**
   - Cosign image signing (mandatory)
   - SBOM generation and validation (SPDX/CycloneDX)
   - SLSA Level 3 provenance
   - Gatekeeper admission control
   - No unsigned images allowed

4. **Identity & Access**
   - HashiCorp Vault with HSM integration
   - External Secrets Operator
   - Minimal-scope RBAC
   - Service account per workload
   - mTLS service-to-service (Istio)

5. **Observability & Audit**
   - Immutable audit logs to SIEM
   - Prometheus/Grafana OT metrics
   - Hubble network flow visibility
   - 90-day audit retention
   - Real-time alerting

## 📦 Prerequisites

### Hardware Requirements

- **OT Cluster**: 5 worker nodes (16 CPU, 64GB RAM each)
- **HSM**: Thales Luna SA or equivalent
- **Network**: Physically isolated VLANs
- **Storage**: SAN/NAS with backup capability

### Software Requirements

- Kubernetes 1.28+
- Helm 3.12+
- kubectl 1.28+
- Cilium CLI 0.15+
- Istio 1.19+
- Cosign 2.0+

### Access Requirements

- Corporate IdP (SAML/OIDC)
- Bastion host access
- VPN to management network
- OT operator credentials

## 🚀 Quick Start

### Local Development (Testing)

Test the platform locally with **kind** (Kubernetes in Docker):

```bash
git clone https://github.com/bandidood/energy-k8s-platform.git
cd energy-k8s-platform

# One-command setup (requires Docker, kubectl, kind, helm)
./local-dev/setup-local-env.sh

# Access Grafana dashboard
./local-dev/start-dashboard.sh
# Open http://localhost:3000 (admin/admin)
```

**Setup time**: ~5 minutes  
**See**: `local-dev/README.md` for full documentation

### Production Deployment

#### 1. Clone Repository

```bash
git clone https://github.com/bandidood/energy-k8s-platform.git
cd energy-k8s-platform
```

### 2. Configure Environment

```bash
# Set cluster contexts
export OT_KUBECONFIG=~/.kube/ot-cluster
export IT_KUBECONFIG=~/.kube/it-cluster
export ADMIN_KUBECONFIG=~/.kube/admin-cluster

# Configure Vault
export VAULT_ADDR=https://vault.management.svc:8200
export VAULT_TOKEN=<token>
```

### 3. Deploy Core Components

```bash
# Phase 1: Control plane hardening
kubectl apply -f clusters/ot-cluster/cluster-config.yaml
kubectl apply -f security/rbac/ot-rbac.yaml

# Phase 2: Microsegmentation
kubectl apply -f network-policies/
kubectl apply -f gatekeeper-policies/

# Phase 3: Service mesh & gateway
kubectl apply -f service-mesh/istio/
kubectl apply -f gateway/opcua/
```

### 4. Validate Deployment

```bash
# Run validation script
./scripts/validate-deployment.sh

# Check security posture
./scripts/security-audit.sh
```

## 📚 Deployment Phases

Detailed deployment procedures are documented in [DEPLOYMENT_PHASES.md](docs/DEPLOYMENT_PHASES.md).

- **Phase 0**: Initial audit & preparation
- **Phase 1**: Control plane hardening & Vault setup
- **Phase 2**: Microsegmentation & admission control
- **Phase 3**: Service mesh, runtime security & gateway deployment
- **Phase 4**: Red team testing & production cutover

## 🧩 Components

### Core Infrastructure

| Component | Version | Purpose |
|-----------|---------|---------|
| Kubernetes | 1.28+ | Container orchestration |
| Cilium | 1.14+ | eBPF networking & security |
| Istio | 1.19+ | Service mesh (mTLS) |
| Vault | 1.15+ | Secrets management (HSM) |

### Security

| Component | Version | Purpose |
|-----------|---------|---------|
| Falco | 0.36+ | Runtime threat detection |
| Gatekeeper | 3.14+ | Admission control (OPA) |
| Cosign | 2.0+ | Image signing & verification |
| Zeek | 5.0+ | Industrial NIDS |

### Observability

| Component | Version | Purpose |
|-----------|---------|---------|
| Prometheus | 2.48+ | Metrics collection |
| Grafana | 10.2+ | Visualization & dashboards |
| Elasticsearch | 8.11+ | Log aggregation |
| Hubble | 1.14+ | Network flow observability |

### OT Gateway

| Protocol | Port | Status |
|----------|------|--------|
| OPC-UA | 4840 | ✅ Supported |
| Modbus TCP | 502 | ✅ Supported |
| Modbus RTU | Serial | 🔄 Planned |
| DNP3 | 20000 | 🔄 Planned |

## ✅ Validation Checklist

Use this checklist to validate security posture:

### Network Security
- [ ] API server/etcd TLS + RBAC minimized
- [ ] Default-deny NetworkPolicy applied by namespace
- [ ] No pods can reach Internet from OT cluster
- [ ] DMZ gateway isolates PLC network
- [ ] Cilium/Hubble observability enabled

### Supply Chain
- [ ] Image signing enforced (cosign)
- [ ] SBOM verified for all images
- [ ] Gatekeeper blocks unsigned images
- [ ] Private registry with signed images only
- [ ] SLSA provenance available

### Secrets Management
- [ ] Vault + HSM operational
- [ ] External Secrets Operator configured
- [ ] No secrets in ConfigMaps
- [ ] Auto-rotation enabled
- [ ] Vault audit logs to SIEM

### Runtime Security
- [ ] Falco OT rules active
- [ ] SIEM correlating logs
- [ ] No privileged containers in OT namespace
- [ ] Read-only root filesystems
- [ ] PodSecurityStandards enforced

### Service Mesh
- [ ] mTLS service-to-service
- [ ] Strict PeerAuthentication
- [ ] AuthorizationPolicies deny-by-default
- [ ] Mutual TLS verified

## 🛠️ Operations

### Daily Operations

```bash
# Check cluster health
kubectl get nodes
kubectl get pods -A | grep -v Running

# Review Falco alerts
kubectl logs -n security daemonset/falco | grep CRITICAL

# Check PLC gateway status
kubectl logs -n dmz deployment/opcua-modbus-gateway
```

### Incident Response

1. **Security Alert**
   ```bash
   # Isolate affected pod
   kubectl label pod <pod> quarantine=true -n ot-control
   kubectl apply -f network-policies/quarantine.yaml
   
   # Collect forensics
   kubectl logs <pod> -n ot-control > incident.log
   kubectl exec <pod> -n ot-control -- ps aux > processes.txt
   ```

2. **Performance Degradation**
   ```bash
   # Check resource usage
   kubectl top nodes
   kubectl top pods -n ot-control
   
   # Review metrics
   # Open Grafana dashboard: http://grafana.monitoring.svc
   ```

### Backup & Recovery

```bash
# Backup etcd
ETCDCTL_API=3 etcdctl snapshot save backup.db

# Backup Vault
vault operator raft snapshot save vault-backup.snap

# Test restore procedure
vault operator raft snapshot restore vault-backup.snap
```

## 🤝 Contributing

1. Fork the repository
2. Create feature branch (`git checkout -b feature/amazing-feature`)
3. Commit changes (`git commit -m 'Add amazing feature'`)
4. Push to branch (`git push origin feature/amazing-feature`)
5. Open Pull Request

### Security Contributions

For security vulnerabilities, please email: security@energy-platform.local

Do not create public issues for security concerns.

## 📄 License

This project is licensed under the MIT License - see [LICENSE](LICENSE) file.

## 📞 Support

- **Documentation**: [docs/](docs/)
- **Runbooks**: [docs/runbooks/](docs/runbooks/)
- **Issues**: GitHub Issues
- **Security**: security@energy-platform.local

## 🙏 Acknowledgments

- IEC 62443 Industrial Security Standards
- CISA ICS Security Guidelines
- Kubernetes SIG Security
- CNCF Cloud Native Security Whitepaper
- Energy Sector Security Best Practices

---

**⚠️ Important**: This platform handles critical infrastructure. Always follow change management procedures and conduct thorough testing before production deployment.
