# Scripts Directory

Automated operational scripts for the Energy K8s OT Platform implementing security controls, observability, and incident response procedures.

## 📁 Directory Structure

```
scripts/
├── security/                    # Security validation and scanning
│   ├── supply-chain-validation.sh
│   └── vuln-scan-and-patch.sh
├── kpi-monitoring/             # Security KPI tracking
│   └── security-kpis.sh
├── incident-response/          # Incident response playbooks
│   └── ot-incident-playbook.sh
├── observability/              # Correlated observability
│   └── correlated-observability.sh
└── validation/                 # Pre-deployment validation
```

## 🔒 Security Scripts

### supply-chain-validation.sh

Validates supply chain security for all deployed container images.

**Purpose**: Ensures 100% compliance with image signing, SBOM, and SLSA provenance requirements.

**Usage**:
```bash
./scripts/security/supply-chain-validation.sh [namespace]

# Examples
./scripts/security/supply-chain-validation.sh ot-control
./scripts/security/supply-chain-validation.sh dmz
```

**Checks**:
- ✅ Image signature verification (cosign)
- ✅ SBOM presence (CycloneDX or SPDX)
- ✅ SLSA provenance attestation
- ✅ Gatekeeper policy compliance

**Outputs**:
- JSON report: `supply-chain-report-YYYYMMDD-HHMMSS.json`
- Prometheus metrics pushed to pushgateway (if configured)

**Exit Codes**:
- `0`: All images compliant
- `1`: Unsigned images detected (critical violation)

**Metrics Exported**:
- `supply_chain_signed_images_percentage`
- `supply_chain_sbom_percentage`
- `supply_chain_slsa_percentage`
- `supply_chain_unsigned_images_total`

---

### vuln-scan-and-patch.sh

Scans container images and cluster nodes for CVEs, generates patch recommendations.

**Purpose**: Tracks vulnerabilities and provides automated patch guidance with rolling update plans.

**Usage**:
```bash
./scripts/security/vuln-scan-and-patch.sh [namespace] [severity]

# Examples
./scripts/security/vuln-scan-and-patch.sh ot-control HIGH
./scripts/security/vuln-scan-and-patch.sh dmz CRITICAL
```

**Features**:
- Trivy image scanning for CVEs
- kube-bench CIS compliance checks on nodes
- Node patch currency tracking
- Automated rolling update plan generation

**Outputs**:
- Reports directory: `./vuln-reports/`
- Trivy scan results: `trivy-<image>-TIMESTAMP.json`
- kube-bench results: `kube-bench-<node>-TIMESTAMP.txt`
- Consolidated report: `consolidated-vuln-report-TIMESTAMP.json`

**SLA**:
- CRITICAL CVEs: Patch within 24 hours
- HIGH CVEs: Patch within 7 days
- MEDIUM CVEs: Patch within 30 days

**Exit Codes**:
- `0`: No critical vulnerabilities
- `1`: Critical vulnerabilities detected

---

## 📊 KPI Monitoring

### security-kpis.sh

Tracks security KPIs and metrics across the platform.

**Purpose**: Measures security posture with actionable metrics for compliance reporting.

**Usage**:
```bash
./scripts/kpi-monitoring/security-kpis.sh
```

**KPIs Tracked**:

| KPI | Target | Description |
|-----|--------|-------------|
| **MTTD** | <15 min | Mean Time to Detect security incidents |
| **MTTR** | <60 min | Mean Time to Respond to incidents |
| **Signed Images %** | 100% | Percentage of deployed images with signatures |
| **NetworkPolicy Violations** | <50/day | Network policy denials (24h window) |
| **Node Compliance %** | 100% | CIS benchmark compliance (kube-bench) |
| **Patch Currency %** | >80% | Nodes patched within 30 days |

**Data Sources**:
- Elasticsearch (SIEM) for MTTD/MTTR
- Kubernetes API for image verification
- Prometheus for network violations
- Node annotations for compliance scores

**Outputs**:
- JSON report: `security-kpi-report-TIMESTAMP.json`
- Prometheus metrics (pushed to pushgateway)

**Example Output**:
```
[KPI 1] Mean Time to Detect (MTTD)
  Total Incidents (30d): 12
  Average MTTD: 8.5 minutes
  Status: ✓ EXCELLENT (Target: <15 min)

[KPI 3] Signed Container Images
  Total Images: 47
  Signed Images: 47
  Percentage: 100.00%
  Status: ✓ COMPLIANT (Target: 100%)
```

---

## 🚨 Incident Response

### ot-incident-playbook.sh

Automated incident response playbook for OT security incidents.

**Purpose**: Executes standardized incident response procedures with RTO of 15 minutes.

**Usage**:
```bash
./scripts/incident-response/ot-incident-playbook.sh [incident-id] [type] [namespace] [pod]

# Examples
./scripts/incident-response/ot-incident-playbook.sh INC-001 compromised-pod ot-control pod-xyz
./scripts/incident-response/ot-incident-playbook.sh INC-002 unauthorized-access ot-control
./scripts/incident-response/ot-incident-playbook.sh INC-003 malware dmz gateway-pod
```

**Incident Types**:
- `compromised-pod`: Pod compromise or container breakout
- `unauthorized-access`: RBAC violations or suspicious auth activity
- `malware`: Malicious code detected by Falco
- `unknown`: General security incident

**Response Phases** (RTO: 15 minutes):

1. **Detection & Assessment** (0-2 min)
   - Collect cluster state snapshot
   - Analyze Falco alerts
   - Determine severity (CRITICAL/HIGH/MEDIUM)

2. **Containment** (2-5 min)
   - Quarantine affected pod with NetworkPolicy
   - Label pod: `quarantine=true`
   - Verify air-gap integrity
   - Create filesystem snapshot

3. **Forensics Collection** (5-10 min)
   - Collect pod logs (current + previous)
   - Extract process list and network connections
   - Query Hubble for network flows
   - Retrieve SIEM events and audit logs

4. **Eradication** (10-15 min)
   - Terminate compromised pod
   - Rotate service account tokens
   - Scan all namespace images for vulns

5. **Recovery & Validation** (15-30 min)
   - Rollback deployment to known-good version
   - Validate image signatures and SBOMs
   - Verify network policy enforcement

6. **Post-Incident Activities**
   - Generate incident report (Markdown)
   - Archive forensics (`incident-forensics-<ID>.tar.gz`)
   - Send alerts to PagerDuty/Slack
   - Calculate RTO/RPO metrics

**Outputs**:
- Forensics directory: `./incident-forensics-<ID>/`
- Incident report: `incident-forensics-<ID>/incident-report.md`
- Archived evidence: `incident-forensics-<ID>.tar.gz`

**Forensic Artifacts**:
- `pods-state.txt` - Pod status snapshot
- `network-policies.yaml` - Active policies
- `falco-alerts.txt` - Security alerts
- `pod-logs.txt` - Container logs
- `processes.txt` - Running processes
- `network-connections.txt` - Active connections
- `hubble-flows.json` - Network flows
- `siem-events.json` - Correlated SIEM events
- `audit-logs.txt` - Kubernetes audit trail

**Integration**:
- PagerDuty: Set `PAGERDUTY_KEY` environment variable
- Slack: Configure webhook URL

---

## 🔍 Observability

### correlated-observability.sh

Generates correlated observability reports integrating logs, traces, and metrics.

**Purpose**: Provides unified view across Prometheus, Elasticsearch (SIEM), and Jaeger for comprehensive troubleshooting.

**Usage**:
```bash
./scripts/observability/correlated-observability.sh [namespace] [time-range] [query-type]

# Examples
./scripts/observability/correlated-observability.sh ot-control 1h full
./scripts/observability/correlated-observability.sh dmz 24h metrics
./scripts/observability/correlated-observability.sh ot-control 6h logs
```

**Query Types**:
- `full`: All observability data (logs + metrics + traces)
- `metrics`: Prometheus metrics only
- `logs`: Elasticsearch logs and Falco alerts
- `traces`: Jaeger distributed traces

**Data Sources**:

1. **Metrics** (Prometheus):
   - CPU/memory usage by pod
   - Network policy violations
   - Pod restart counts
   - HTTP 5xx error rates (Istio)

2. **Logs** (Elasticsearch):
   - Error-level logs (last 50)
   - Falco security alerts (last 20)
   - Trace ID correlation

3. **Traces** (Jaeger):
   - Distributed traces
   - Slow traces (>1s latency)
   - Error traces
   - Span analysis

**Outputs**:
- HTML report: `observability-report-YYYYMMDD-HHMMSS.html`
- Interactive dashboard with links to Grafana/Prometheus/Jaeger/Kibana

**Report Sections**:
- 📊 Metrics Overview
- 📝 Logs Analysis
- 🔍 Distributed Traces
- 🔗 Correlated Insights & Recommendations

**Correlation Features**:
- Automatic anomaly detection
- Cross-reference trace IDs between logs and traces
- Actionable recommendations based on patterns
- Direct links to detailed dashboards

**Example Insights**:
```
⚠️  HIGH NETWORK POLICY VIOLATIONS detected. Review network-policies/ configuration.
⚠️  Multiple pod restarts detected. Check pod logs for crash patterns.
🔴 Falco security alerts detected (3). Immediate investigation required.
```

---

## 🔧 Configuration

### Environment Variables

**Prometheus Pushgateway** (for metrics export):
```bash
export PROMETHEUS_PUSHGATEWAY=http://pushgateway.monitoring.svc:9091
```

**SIEM/Elasticsearch**:
```bash
export ELASTICSEARCH_URL=http://siem.management.svc:9200
```

**Prometheus**:
```bash
export PROMETHEUS_URL=http://prometheus.monitoring.svc:9090
```

**Jaeger**:
```bash
export JAEGER_URL=http://jaeger.monitoring.svc:16686
```

**Grafana**:
```bash
export GRAFANA_URL=http://grafana.monitoring.svc:3000
```

**PagerDuty**:
```bash
export PAGERDUTY_KEY=<your-routing-key>
```

---

## 📅 Automation & Scheduling

### Recommended CronJobs

Deploy Kubernetes CronJobs for automated execution:

```yaml
# Supply chain validation - daily
apiVersion: batch/v1
kind: CronJob
metadata:
  name: supply-chain-validation
  namespace: security
spec:
  schedule: "0 2 * * *"  # 2 AM daily
  jobTemplate:
    spec:
      template:
        spec:
          containers:
          - name: validation
            image: registry.internal/security-tools:latest
            command: ["/scripts/security/supply-chain-validation.sh", "ot-control"]
```

```yaml
# Vulnerability scanning - weekly
apiVersion: batch/v1
kind: CronJob
metadata:
  name: vuln-scan
  namespace: security
spec:
  schedule: "0 3 * * 0"  # 3 AM Sunday
  jobTemplate:
    spec:
      template:
        spec:
          containers:
          - name: scanner
            image: registry.internal/security-tools:latest
            command: ["/scripts/security/vuln-scan-and-patch.sh", "ot-control", "HIGH"]
```

```yaml
# KPI monitoring - daily
apiVersion: batch/v1
kind: CronJob
metadata:
  name: security-kpis
  namespace: security
spec:
  schedule: "0 8 * * *"  # 8 AM daily
  jobTemplate:
    spec:
      template:
        spec:
          containers:
          - name: kpi-monitor
            image: registry.internal/security-tools:latest
            command: ["/scripts/kpi-monitoring/security-kpis.sh"]
```

---

## 🔐 Permissions Required

Scripts require specific RBAC permissions:

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: security-scripts-role
rules:
- apiGroups: [""]
  resources: ["pods", "pods/log", "pods/exec", "nodes", "events", "secrets", "serviceaccounts"]
  verbs: ["get", "list", "watch", "create", "delete"]
- apiGroups: ["apps"]
  resources: ["deployments", "replicasets"]
  verbs: ["get", "list", "patch", "update"]
- apiGroups: ["networking.k8s.io"]
  resources: ["networkpolicies"]
  verbs: ["get", "list", "create"]
- apiGroups: ["batch"]
  resources: ["jobs"]
  verbs: ["get", "list", "create"]
```

---

## 🧪 Testing

### Validate Script Functionality

```bash
# Test supply chain validation (should pass in compliant environment)
./scripts/security/supply-chain-validation.sh ot-control
echo $?  # Should be 0

# Test vuln scanning
./scripts/security/vuln-scan-and-patch.sh ot-control HIGH

# Test KPI collection
./scripts/kpi-monitoring/security-kpis.sh

# Test incident playbook (dry-run)
./scripts/incident-response/ot-incident-playbook.sh TEST-001 unknown ot-control

# Test observability report
./scripts/observability/correlated-observability.sh ot-control 1h full
```

---

## 📈 Metrics & Dashboards

All scripts export Prometheus metrics for tracking over time.

**Grafana Dashboard**: Import `monitoring/grafana/security-kpi-dashboard.json`

**Key Panels**:
- Supply chain compliance trend
- Vulnerability scan results over time
- MTTD/MTTR trend lines
- Network policy violation rate
- Node compliance scores

---

## 🚀 Quick Start

### Prerequisites

Install required tools:
```bash
# Cosign for image signing verification
curl -O -L "https://github.com/sigstore/cosign/releases/latest/download/cosign-linux-amd64"
sudo mv cosign-linux-amd64 /usr/local/bin/cosign
sudo chmod +x /usr/local/bin/cosign

# Trivy for vulnerability scanning
curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin

# jq for JSON processing
sudo apt-get install jq  # Debian/Ubuntu
sudo yum install jq      # RHEL/CentOS

# bc for calculations
sudo apt-get install bc
```

### Run All Validations

```bash
# Make scripts executable
chmod +x scripts/**/*.sh

# Execute full security validation suite
./scripts/security/supply-chain-validation.sh ot-control
./scripts/security/vuln-scan-and-patch.sh ot-control HIGH
./scripts/kpi-monitoring/security-kpis.sh
./scripts/observability/correlated-observability.sh ot-control 24h full
```

---

## 📞 Support

For issues or questions:
- **Security Scripts**: security-team@energy-platform.local
- **Incident Response**: soc@energy-platform.local
- **General Support**: devops@energy-platform.local

---

## 🔄 Version History

- **v1.0.0** (2024-01): Initial release with supply chain validation, vuln scanning, KPI monitoring, incident response, and correlated observability
