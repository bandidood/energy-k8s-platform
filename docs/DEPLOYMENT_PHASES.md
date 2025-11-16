# Deployment Phases - Energy K8s OT Platform

## Phase 0: Initial Audit & Preparation

### Objectives
- Conduct comprehensive audit of existing OT infrastructure
- Establish network isolation and bastion access
- Create inventory of PLC/RTU/SCADA systems

### Tasks
1. **Network Audit**
   ```bash
   # Document existing VLANs and network segments
   # Map OT network (10.0.5.0/24)
   # Map IT network (10.0.20.0/24)
   # Map Management network (10.0.30.0/24)
   ```

2. **Physical Isolation**
   - Configure firewall rules between OT/IT/Management zones
   - Set up bastion host in management VLAN (10.0.11.0/24)
   - Implement hardware HSM for cryptographic keys

3. **Team Preparation**
   - Security team training on OT-specific threats
   - Operations team training on Kubernetes + OT
   - Incident response runbook creation

### Deliverables
- [ ] Network topology diagram
- [ ] Asset inventory (all PLCs, RTUs, SCADA systems)
- [ ] Risk assessment report
- [ ] Initial security baseline

---

## Phase 1: Control Plane Hardening & Vault Setup

### Objectives
- Deploy and harden Kubernetes control plane
- Establish HashiCorp Vault with HSM integration
- Configure immutable audit logging to SIEM

### Prerequisites
- Phase 0 complete
- Kubernetes nodes provisioned
- HSM hardware installed and configured

### Deployment Steps

#### 1.1 Deploy Hardened OT Cluster
```bash
# Apply OT cluster configuration
kubectl apply -f clusters/ot-cluster/cluster-config.yaml

# Verify control plane components
kubectl get pods -n kube-system

# Apply audit policy
kubectl apply -f security/rbac/ot-rbac.yaml
```

#### 1.2 Deploy HashiCorp Vault
```bash
# Install Vault with Helm
helm repo add hashicorp https://helm.releases.hashicorp.com
helm install vault hashicorp/vault \
  --namespace management \
  --values vault-config/vault-config.hcl

# Initialize Vault with HSM
vault operator init -recovery-shares=5 -recovery-threshold=3

# Configure Kubernetes auth
vault auth enable kubernetes
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc:443"
```

#### 1.3 Configure SIEM Integration
```bash
# Deploy log forwarder
kubectl apply -f monitoring/elk/filebeat-config.yaml

# Verify logs reaching SIEM
curl -X GET "siem.management.svc:9200/_cat/indices?v"
```

### Validation
```bash
# Verify API server hardening
kubectl get --raw /metrics | grep apiserver_audit

# Test audit logging
kubectl create deployment test --image=nginx -n ot-control
# Check SIEM for audit event

# Verify Vault health
kubectl exec -it vault-0 -n management -- vault status
```

### Deliverables
- [ ] Hardened control plane deployed
- [ ] Vault operational with HSM
- [ ] Audit logs flowing to SIEM
- [ ] Phase 1 validation report

---

## Phase 2: Microsegmentation & Admission Control

### Objectives
- Implement Cilium eBPF-based network policies
- Deploy OPA Gatekeeper with image signing enforcement
- Establish zero-trust network architecture

### Deployment Steps

#### 2.1 Deploy Cilium CNI
```bash
# Install Cilium with eBPF
helm repo add cilium https://helm.cilium.io/
helm install cilium cilium/cilium \
  --namespace kube-system \
  --values security/cilium/cilium-config.yaml

# Verify Cilium status
cilium status --wait

# Enable Hubble observability
cilium hubble enable --ui
```

#### 2.2 Apply Network Policies
```bash
# Apply default-deny policies
kubectl apply -f network-policies/ot-default-deny.yaml

# Apply DMZ isolation
kubectl apply -f network-policies/service-mesh-mtls.yaml

# Verify policies
kubectl get networkpolicies -A
```

#### 2.3 Deploy Gatekeeper
```bash
# Install Gatekeeper
kubectl apply -f https://raw.githubusercontent.com/open-policy-agent/gatekeeper/master/deploy/gatekeeper.yaml

# Apply constraint templates
kubectl apply -f gatekeeper-policies/signed-images-template.yaml
kubectl apply -f gatekeeper-policies/sbom-validation.yaml

# Test enforcement
kubectl run test --image=unsigned-image:latest -n ot-control
# Should be denied
```

### Validation
```bash
# Test network segmentation
kubectl exec -it <pod> -n ot-control -- curl http://external.com
# Should fail (no external access)

# Verify Gatekeeper enforcement
kubectl get constraints

# Test Hubble observability
hubble observe --namespace ot-control
```

### Deliverables
- [ ] Cilium CNI deployed
- [ ] Default-deny network policies enforced
- [ ] Gatekeeper admission control active
- [ ] Microsegmentation validation report

---

## Phase 3: Service Mesh, Runtime Security & Gateway Deployment

### Objectives
- Deploy Istio service mesh with strict mTLS
- Configure Falco runtime security with OT-specific rules
- Deploy OPC-UA/Modbus gateway in DMZ

### Deployment Steps

#### 3.1 Deploy Istio Service Mesh
```bash
# Install Istio operator
istioctl operator init

# Apply OT mesh configuration
kubectl apply -f service-mesh/istio/istio-config.yaml

# Verify mTLS
istioctl x describe pod <pod-name> -n ot-control
```

#### 3.2 Deploy Falco Runtime Security
```bash
# Install Falco with Helm
helm repo add falcosecurity https://falcosecurity.github.io/charts
helm install falco falcosecurity/falco \
  --namespace security \
  --values security/falco/falco-rules.yaml

# Verify Falco is running
kubectl get pods -n security | grep falco

# Test OT-specific rules
kubectl exec -it <pod> -n ot-control -- /bin/sh
# Should trigger "Shell Spawned in OT Container" alert
```

#### 3.3 Deploy Protocol Gateway
```bash
# Create DMZ namespace with Istio injection
kubectl apply -f gateway/opcua/gateway-deployment.yaml

# Verify gateway connectivity to PLCs
kubectl logs -n dmz deployment/opcua-modbus-gateway

# Test OPC-UA connection
# opcua-client opc.tcp://protocol-gateway.dmz.svc:4840
```

#### 3.4 Deploy Industrial NIDS (Zeek/Suricata)
```bash
# Deploy Zeek for protocol analysis
kubectl apply -f security/nids/zeek-deployment.yaml

# Configure ICS/SCADA detection rules
kubectl apply -f security/nids/ics-rules.yaml
```

### Validation
```bash
# Verify mTLS between services
istioctl proxy-config secret <pod-name> -n ot-control

# Check Falco alerts
kubectl logs -n security daemonset/falco | grep CRITICAL

# Test gateway protocol filtering
# Attempt Modbus write operation (should be blocked)
```

### Deliverables
- [ ] Service mesh with mTLS enforced
- [ ] Falco runtime protection active
- [ ] OPC-UA/Modbus gateway operational
- [ ] NIDS monitoring traffic
- [ ] Phase 3 security validation

---

## Phase 4: Red Team Testing & Production Cutover

### Objectives
- Conduct comprehensive Red Team assessment
- Execute DR/cutover procedures
- Validate production readiness

### Red Team Testing Scenarios

#### 4.1 Attack Scenarios
```bash
# Scenario 1: Container breakout attempt
kubectl exec -it <pod> -n ot-control -- mount /host

# Scenario 2: Lateral movement
kubectl exec -it <pod> -n dmz -- curl http://ot-control-service:8443

# Scenario 3: Privilege escalation
kubectl auth can-i create pods --as=system:serviceaccount:ot-control:plc-adapter

# Scenario 4: Supply chain compromise
docker pull malicious-image:latest
kubectl run evil --image=malicious-image:latest -n ot-control
```

#### 4.2 Expected Defenses
- ✅ Falco detects suspicious process execution
- ✅ Network policies block unauthorized connections
- ✅ RBAC prevents privilege escalation
- ✅ Gatekeeper blocks unsigned images

### DR/Cutover Procedures

#### 4.3 Disaster Recovery Test
```bash
# Simulate etcd failure
kubectl delete pod etcd-0 -n kube-system

# Verify automatic recovery
kubectl get pods -n kube-system -w

# Test Vault backup restore
vault operator raft snapshot save backup.snap
vault operator raft snapshot restore backup.snap
```

#### 4.4 Production Cutover
```bash
# 1. Final validation checklist
./scripts/pre-cutover-validation.sh

# 2. Enable traffic to new platform
kubectl patch service legacy-scada -p '{"spec":{"selector":{"version":"new"}}}'

# 3. Monitor for 4 hours
watch -n 30 'kubectl top nodes; kubectl get pods -A | grep -v Running'

# 4. Rollback procedure (if needed)
kubectl patch service legacy-scada -p '{"spec":{"selector":{"version":"legacy"}}}'
```

### Final Validation Checklist

#### Security Controls
- [ ] API server/etcd TLS + RBAC minimized
- [ ] Default-deny NetworkPolicy applied by namespace
- [ ] Image signing enforced (cosign) + SBOM verified
- [ ] Vault + HSM for sensitive keys
- [ ] Falco OT rules active, SIEM correlating logs
- [ ] No direct Internet access to OT cluster
- [ ] mTLS service-to-service communication
- [ ] Runtime security (Falco) detecting anomalies
- [ ] Audit logs immutable and retained 90 days

#### Operational Readiness
- [ ] Runbooks created for all critical operations
- [ ] Incident response procedures tested
- [ ] DR site configured and tested
- [ ] Monitoring dashboards operational
- [ ] Alerting rules validated
- [ ] Backup/restore procedures tested
- [ ] Team trained on new platform

#### Performance & Availability
- [ ] Control loop latency < 100ms (P99)
- [ ] PLC connectivity 99.9% uptime
- [ ] etcd latency < 500ms (P99)
- [ ] Resource utilization < 70% during peak
- [ ] Pod disruption budgets enforced

### Deliverables
- [ ] Red Team assessment report
- [ ] DR/cutover executed successfully
- [ ] Production validation complete
- [ ] Final security audit passed
- [ ] Operational handoff documentation

---

## Rollback Procedures

### Emergency Rollback
If critical issues arise during any phase:

```bash
# 1. Stop traffic to new platform
kubectl scale deployment --all --replicas=0 -n ot-control

# 2. Restore legacy systems
systemctl start legacy-scada

# 3. Document issues
./scripts/incident-report.sh

# 4. Investigate and remediate
# Review logs, metrics, and security events
```

### Post-Deployment Monitoring

```bash
# Monitor key metrics (first 30 days)
watch -n 60 'kubectl top nodes; kubectl get events -A --sort-by=.lastTimestamp | tail -20'

# Weekly security review
kubectl get pods -A -o json | jq '.items[] | select(.spec.containers[].securityContext.privileged == true)'

# Monthly DR drill
./scripts/dr-test.sh
```
