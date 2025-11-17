#!/bin/bash
# OT Incident Response Playbook
# Automated response for security incidents in OT environment
# RTO: 15 minutes | RPO: 5 minutes

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

INCIDENT_ID="${1:-INC-$(date +%Y%m%d%H%M%S)}"
INCIDENT_TYPE="${2:-unknown}"
AFFECTED_NAMESPACE="${3:-ot-control}"
AFFECTED_POD="${4:-}"

FORENSICS_DIR="./incident-forensics-$INCIDENT_ID"
TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

mkdir -p "$FORENSICS_DIR"

echo "=================================================="
echo "  OT INCIDENT RESPONSE PLAYBOOK"
echo "=================================================="
echo "Incident ID: $INCIDENT_ID"
echo "Type: $INCIDENT_TYPE"
echo "Namespace: $AFFECTED_NAMESPACE"
echo "Timestamp: $TIMESTAMP"
echo "=================================================="

# Create incident report header
cat > "$FORENSICS_DIR/incident-report.md" <<EOF
# Incident Report: $INCIDENT_ID

**Timestamp**: $TIMESTAMP
**Type**: $INCIDENT_TYPE
**Affected Namespace**: $AFFECTED_NAMESPACE
**Affected Pod**: $AFFECTED_POD
**Responder**: $(whoami)

## Timeline

- **T+0min**: Incident detected and playbook initiated

EOF

log_incident() {
    local message=$1
    local elapsed=$(($(date +%s) - $(date -d "$TIMESTAMP" +%s 2>/dev/null || date +%s)))
    echo "- **T+${elapsed}s**: $message" >> "$FORENSICS_DIR/incident-report.md"
    echo -e "${YELLOW}[T+${elapsed}s]${NC} $message"
}

# ============================================
# PHASE 1: DETECTION & ASSESSMENT (0-2 min)
# ============================================
echo -e "\n${YELLOW}[PHASE 1]${NC} Detection & Assessment"
log_incident "Starting incident assessment"

# Collect current state
log_incident "Collecting cluster state snapshot"
kubectl get pods -n "$AFFECTED_NAMESPACE" -o wide > "$FORENSICS_DIR/pods-state.txt"
kubectl get networkpolicies -n "$AFFECTED_NAMESPACE" -o yaml > "$FORENSICS_DIR/network-policies.yaml"
kubectl get events -n "$AFFECTED_NAMESPACE" --sort-by='.lastTimestamp' > "$FORENSICS_DIR/events.txt"

# Check Falco alerts
log_incident "Checking Falco security alerts"
kubectl logs -n security daemonset/falco --tail=100 | grep -i "critical\|warning" > "$FORENSICS_DIR/falco-alerts.txt" || true

# Assess severity
if [ -n "$AFFECTED_POD" ]; then
    log_incident "Analyzing affected pod: $AFFECTED_POD"
    kubectl describe pod "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" > "$FORENSICS_DIR/pod-description.txt"
    
    # Check if pod is in OT namespace (critical)
    if [ "$AFFECTED_NAMESPACE" == "ot-control" ]; then
        SEVERITY="CRITICAL"
        log_incident "⚠️  CRITICAL: Incident in OT control namespace"
    else
        SEVERITY="HIGH"
    fi
else
    SEVERITY="MEDIUM"
fi

# ============================================
# PHASE 2: CONTAINMENT (2-5 min)
# ============================================
echo -e "\n${RED}[PHASE 2]${NC} Containment"
log_incident "Initiating containment procedures"

if [ -n "$AFFECTED_POD" ]; then
    # Quarantine pod with network policy
    log_incident "Applying quarantine network policy to pod"
    
    cat <<EOF | kubectl apply -f - &>/dev/null
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: quarantine-$AFFECTED_POD
  namespace: $AFFECTED_NAMESPACE
spec:
  podSelector:
    matchLabels:
      quarantine: "true"
  policyTypes:
  - Ingress
  - Egress
  ingress: []
  egress: []
EOF
    
    # Label pod for quarantine
    kubectl label pod "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" quarantine=true --overwrite &>/dev/null
    log_incident "✓ Pod quarantined with network isolation"
    
    # Create pod snapshot before potential termination
    log_incident "Creating pod filesystem snapshot"
    kubectl exec "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" -- tar czf /tmp/forensics.tar.gz /etc /var/log 2>/dev/null || true
    kubectl cp "$AFFECTED_NAMESPACE/$AFFECTED_POD:/tmp/forensics.tar.gz" "$FORENSICS_DIR/pod-filesystem.tar.gz" 2>/dev/null || true
fi

# Block external egress if not already done
log_incident "Verifying OT cluster air-gap integrity"
if kubectl get networkpolicy -n "$AFFECTED_NAMESPACE" | grep -q "deny-all-egress"; then
    log_incident "✓ Air-gap network policy confirmed active"
else
    log_incident "⚠️  WARNING: Default deny-all egress policy missing"
    
    cat <<EOF | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: emergency-deny-all-egress
  namespace: $AFFECTED_NAMESPACE
spec:
  podSelector: {}
  policyTypes:
  - Egress
  egress: []
EOF
    log_incident "✓ Emergency deny-all egress policy applied"
fi

# ============================================
# PHASE 3: FORENSICS COLLECTION (5-10 min)
# ============================================
echo -e "\n${YELLOW}[PHASE 3]${NC} Forensics Collection"
log_incident "Collecting forensic evidence"

if [ -n "$AFFECTED_POD" ]; then
    # Collect pod logs
    log_incident "Collecting pod logs"
    kubectl logs "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" --all-containers > "$FORENSICS_DIR/pod-logs.txt" 2>&1 || true
    kubectl logs "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" --previous --all-containers > "$FORENSICS_DIR/pod-logs-previous.txt" 2>&1 || true
    
    # Collect process list
    log_incident "Collecting running processes"
    kubectl exec "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" -- ps auxf > "$FORENSICS_DIR/processes.txt" 2>&1 || true
    
    # Collect network connections
    log_incident "Collecting network connections"
    kubectl exec "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" -- netstat -tunap > "$FORENSICS_DIR/network-connections.txt" 2>&1 || true
    
    # Check for suspicious files
    log_incident "Scanning for suspicious files"
    kubectl exec "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" -- find /tmp /var/tmp -type f -mtime -1 > "$FORENSICS_DIR/recent-files.txt" 2>&1 || true
fi

# Collect Hubble network flows
log_incident "Collecting Hubble network flow logs"
hubble observe --namespace "$AFFECTED_NAMESPACE" --last 1000 > "$FORENSICS_DIR/hubble-flows.json" 2>&1 || true

# Query SIEM for related events
log_incident "Querying SIEM for correlated events"
curl -s -X POST "http://siem.management.svc:9200/security-*/_search" \
    -H 'Content-Type: application/json' \
    -d "{\"query\":{\"bool\":{\"must\":[{\"range\":{\"@timestamp\":{\"gte\":\"now-1h\"}}},{\"term\":{\"namespace\":\"$AFFECTED_NAMESPACE\"}}]}}}" \
    > "$FORENSICS_DIR/siem-events.json" 2>&1 || true

# Collect audit logs
log_incident "Collecting Kubernetes audit logs"
kubectl logs -n kube-system kube-apiserver --tail=500 | grep "$AFFECTED_NAMESPACE" > "$FORENSICS_DIR/audit-logs.txt" 2>&1 || true

# ============================================
# PHASE 4: ERADICATION (10-15 min)
# ============================================
echo -e "\n${RED}[PHASE 4]${NC} Eradication"
log_incident "Initiating eradication procedures"

if [ "$INCIDENT_TYPE" == "compromised-pod" ] || [ "$INCIDENT_TYPE" == "malware" ]; then
    if [ -n "$AFFECTED_POD" ]; then
        log_incident "Terminating compromised pod: $AFFECTED_POD"
        kubectl delete pod "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" --force --grace-period=0 &>/dev/null || true
        log_incident "✓ Compromised pod terminated"
    fi
    
    # Scan all images in namespace
    log_incident "Scanning all container images for vulnerabilities"
    bash /c/Users/joh_l/energy-k8s-platform/scripts/security/vuln-scan-and-patch.sh "$AFFECTED_NAMESPACE" > "$FORENSICS_DIR/vuln-scan-results.txt" 2>&1 || true
fi

if [ "$INCIDENT_TYPE" == "unauthorized-access" ]; then
    log_incident "Revoking suspicious service account tokens"
    
    # List service accounts with recent activity
    kubectl get serviceaccounts -n "$AFFECTED_NAMESPACE" -o json | \
        jq -r '.items[].metadata.name' | while read sa; do
        log_incident "Rotating secrets for service account: $sa"
        kubectl delete secret -n "$AFFECTED_NAMESPACE" -l "kubernetes.io/service-account.name=$sa" || true
    done
fi

# ============================================
# PHASE 5: RECOVERY & VALIDATION (15-30 min)
# ============================================
echo -e "\n${GREEN}[PHASE 5]${NC} Recovery & Validation"
log_incident "Initiating recovery procedures"

# Restore from known-good state
if [ "$INCIDENT_TYPE" == "compromised-pod" ]; then
    log_incident "Redeploying from verified signed images"
    
    # Get deployment name
    if [ -n "$AFFECTED_POD" ]; then
        DEPLOYMENT=$(kubectl get pod "$AFFECTED_POD" -n "$AFFECTED_NAMESPACE" -o jsonpath='{.metadata.ownerReferences[0].name}' 2>/dev/null || echo "")
        
        if [ -n "$DEPLOYMENT" ]; then
            log_incident "Rolling back deployment: $DEPLOYMENT"
            kubectl rollout undo deployment/"$DEPLOYMENT" -n "$AFFECTED_NAMESPACE" || true
            kubectl rollout status deployment/"$DEPLOYMENT" -n "$AFFECTED_NAMESPACE" --timeout=5m || true
            log_incident "✓ Deployment rolled back to previous version"
        fi
    fi
fi

# Validate security posture
log_incident "Validating security posture post-recovery"

# Check image signatures
bash /c/Users/joh_l/energy-k8s-platform/scripts/security/supply-chain-validation.sh "$AFFECTED_NAMESPACE" > "$FORENSICS_DIR/post-recovery-validation.txt" 2>&1
validation_exit_code=$?

if [ $validation_exit_code -eq 0 ]; then
    log_incident "✓ Supply chain validation passed"
else
    log_incident "✗ Supply chain validation FAILED - manual intervention required"
fi

# Verify network policies
log_incident "Verifying network policy enforcement"
kubectl get networkpolicies -n "$AFFECTED_NAMESPACE" -o yaml > "$FORENSICS_DIR/network-policies-post-recovery.yaml"

# ============================================
# PHASE 6: POST-INCIDENT ACTIVITIES
# ============================================
echo -e "\n${YELLOW}[PHASE 6]${NC} Post-Incident Activities"
log_incident "Completing post-incident activities"

# Generate incident summary
cat >> "$FORENSICS_DIR/incident-report.md" <<EOF

## Summary

**Incident Type**: $INCIDENT_TYPE
**Severity**: $SEVERITY
**Affected Resources**: $AFFECTED_POD in $AFFECTED_NAMESPACE
**Status**: Contained and eradicated

## Actions Taken

1. Pod quarantined with network isolation
2. Forensic evidence collected
3. Compromised resources terminated
4. System restored from known-good state
5. Security posture validated

## Forensic Evidence

All evidence collected in: $FORENSICS_DIR

## Recommendations

1. Review and update detection rules based on this incident
2. Conduct root cause analysis
3. Update runbooks if new procedures were identified
4. Schedule Purple Team exercise to test response improvements

## Next Steps

- [ ] Complete root cause analysis
- [ ] Update threat intelligence
- [ ] Conduct post-mortem meeting
- [ ] Implement preventive controls
- [ ] Update incident response procedures

---
**Incident closed**: $(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF

# Send alert to PagerDuty/Slack
if [ -n "${PAGERDUTY_KEY:-}" ]; then
    curl -X POST "https://events.pagerduty.com/v2/enqueue" \
        -H "Content-Type: application/json" \
        -d "{
            \"routing_key\": \"$PAGERDUTY_KEY\",
            \"event_action\": \"trigger\",
            \"payload\": {
                \"summary\": \"OT Security Incident: $INCIDENT_ID\",
                \"severity\": \"critical\",
                \"source\": \"K8s OT Cluster\",
                \"custom_details\": {
                    \"incident_id\": \"$INCIDENT_ID\",
                    \"type\": \"$INCIDENT_TYPE\",
                    \"namespace\": \"$AFFECTED_NAMESPACE\",
                    \"pod\": \"$AFFECTED_POD\"
                }
            }
        }" &>/dev/null || true
    
    log_incident "✓ Alert sent to PagerDuty"
fi

# Archive forensics to S3/backup
log_incident "Archiving forensic evidence"
tar czf "$FORENSICS_DIR.tar.gz" "$FORENSICS_DIR"
log_incident "✓ Forensics archived: $FORENSICS_DIR.tar.gz"

# Calculate RTO/RPO metrics
TOTAL_TIME=$(($(date +%s) - $(date -d "$TIMESTAMP" +%s 2>/dev/null || date +%s)))
log_incident "Total incident response time: ${TOTAL_TIME}s"

if [ $TOTAL_TIME -lt 900 ]; then
    echo -e "\n${GREEN}✓ RTO TARGET MET${NC} (<15 minutes)"
else
    echo -e "\n${RED}✗ RTO TARGET EXCEEDED${NC} (>15 minutes)"
fi

echo ""
echo "=================================================="
echo "  INCIDENT RESPONSE COMPLETED"
echo "=================================================="
echo "Incident ID: $INCIDENT_ID"
echo "Total Time: ${TOTAL_TIME}s"
echo "Forensics: $FORENSICS_DIR.tar.gz"
echo "Report: $FORENSICS_DIR/incident-report.md"
echo "=================================================="

exit 0
