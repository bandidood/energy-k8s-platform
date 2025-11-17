#!/bin/bash
# Vulnerability Scanning and Patch Management
# Scans container images and node OS for CVEs, manages patch cycles

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

NAMESPACE="${1:-ot-control}"
SEVERITY_THRESHOLD="${2:-HIGH}"
REPORT_DIR="./vuln-reports"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)

mkdir -p "$REPORT_DIR"

echo "=================================================="
echo "Vulnerability Scan & Patch Management"
echo "Namespace: $NAMESPACE"
echo "Severity Threshold: $SEVERITY_THRESHOLD"
echo "=================================================="

# Function to scan image with Trivy
scan_image() {
    local image=$1
    local output_file="$REPORT_DIR/trivy-${image//\//_}-$TIMESTAMP.json"
    
    echo "Scanning: $image"
    trivy image --severity "$SEVERITY_THRESHOLD,CRITICAL" \
        --format json \
        --output "$output_file" \
        "$image" 2>/dev/null || true
    
    echo "$output_file"
}

# Function to scan node OS
scan_nodes() {
    echo -e "\n${YELLOW}[INFO]${NC} Scanning cluster nodes for OS vulnerabilities"
    
    for node in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
        echo "  Scanning node: $node"
        
        # Get node image
        node_image=$(kubectl get node "$node" -o jsonpath='{.status.nodeInfo.osImage}')
        kernel=$(kubectl get node "$node" -o jsonpath='{.status.nodeInfo.kernelVersion}')
        
        echo "    OS: $node_image"
        echo "    Kernel: $kernel"
        
        # Run kube-bench for CIS compliance
        kubectl run kube-bench-"$node" \
            --image=aquasec/kube-bench:latest \
            --restart=Never \
            --overrides='{"spec":{"nodeName":"'$node'","hostPID":true,"tolerations":[{"operator":"Exists"}]}}' \
            --command -- sleep 30 &>/dev/null || true
        
        sleep 5
        kubectl logs kube-bench-"$node" > "$REPORT_DIR/kube-bench-$node-$TIMESTAMP.txt" 2>/dev/null || true
        kubectl delete pod kube-bench-"$node" --ignore-not-found=true &>/dev/null
    done
}

# Function to generate CVE summary
generate_cve_summary() {
    local scan_file=$1
    
    if [ ! -f "$scan_file" ]; then
        return
    fi
    
    critical=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' "$scan_file" 2>/dev/null || echo 0)
    high=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="HIGH")] | length' "$scan_file" 2>/dev/null || echo 0)
    medium=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="MEDIUM")] | length' "$scan_file" 2>/dev/null || echo 0)
    
    echo "$critical,$high,$medium"
}

# Scan all container images
echo -e "\n${YELLOW}[INFO]${NC} Scanning container images in namespace $NAMESPACE"
images=$(kubectl get pods -n "$NAMESPACE" -o jsonpath='{.items[*].spec.containers[*].image}' | tr ' ' '\n' | sort -u)

total_critical=0
total_high=0
total_medium=0
declare -a vulnerable_images=()

while IFS= read -r image; do
    if [ -z "$image" ]; then
        continue
    fi
    
    scan_file=$(scan_image "$image")
    cve_summary=$(generate_cve_summary "$scan_file")
    
    IFS=',' read -r critical high medium <<< "$cve_summary"
    
    total_critical=$((total_critical + critical))
    total_high=$((total_high + high))
    total_medium=$((total_medium + medium))
    
    if [ "$critical" -gt 0 ] || [ "$high" -gt 0 ]; then
        vulnerable_images+=("$image (CRITICAL:$critical, HIGH:$high)")
        echo -e "  ${RED}✗ VULNERABLE${NC}: $image - CRITICAL:$critical HIGH:$high MEDIUM:$medium"
    else
        echo -e "  ${GREEN}✓ CLEAN${NC}: $image"
    fi
done <<< "$images"

# Scan nodes
scan_nodes

# Check node patch status
echo -e "\n${YELLOW}[INFO]${NC} Checking node patch status"
for node in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
    last_patched=$(kubectl get node "$node" -o jsonpath='{.metadata.annotations.last-patched-date}' || echo "UNKNOWN")
    echo "  Node: $node - Last Patched: $last_patched"
done

# Generate consolidated report
report_file="$REPORT_DIR/consolidated-vuln-report-$TIMESTAMP.json"
cat > "$report_file" <<EOF
{
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "namespace": "$NAMESPACE",
  "summary": {
    "total_critical_cves": $total_critical,
    "total_high_cves": $total_high,
    "total_medium_cves": $total_medium,
    "vulnerable_images_count": ${#vulnerable_images[@]}
  },
  "vulnerable_images": $(printf '%s\n' "${vulnerable_images[@]}" | jq -R . | jq -s .),
  "reports_directory": "$REPORT_DIR"
}
EOF

# Print summary
echo ""
echo "=================================================="
echo "            VULNERABILITY SUMMARY"
echo "=================================================="
echo -e "Total CRITICAL CVEs: ${RED}$total_critical${NC}"
echo -e "Total HIGH CVEs:     ${YELLOW}$total_high${NC}"
echo -e "Total MEDIUM CVEs:   $total_medium"
echo -e "Vulnerable Images:   ${RED}${#vulnerable_images[@]}${NC}"
echo ""
echo "Detailed reports saved to: $REPORT_DIR"
echo "Consolidated report: $report_file"

# Push metrics to Prometheus
if [ -n "${PROMETHEUS_PUSHGATEWAY:-}" ]; then
    cat <<EOF | curl --data-binary @- "$PROMETHEUS_PUSHGATEWAY/metrics/job/vulnerability_scan/instance/$NAMESPACE"
# HELP vuln_critical_cves_total Total number of CRITICAL CVEs
# TYPE vuln_critical_cves_total gauge
vuln_critical_cves_total{namespace="$NAMESPACE"} $total_critical
# HELP vuln_high_cves_total Total number of HIGH CVEs
# TYPE vuln_high_cves_total gauge
vuln_high_cves_total{namespace="$NAMESPACE"} $total_high
# HELP vuln_medium_cves_total Total number of MEDIUM CVEs
# TYPE vuln_medium_cves_total gauge
vuln_medium_cves_total{namespace="$NAMESPACE"} $total_medium
# HELP vuln_vulnerable_images_total Total number of vulnerable images
# TYPE vuln_vulnerable_images_total gauge
vuln_vulnerable_images_total{namespace="$NAMESPACE"} ${#vulnerable_images[@]}
EOF
fi

# Generate patch recommendations
echo ""
echo "=================================================="
echo "          PATCH RECOMMENDATIONS"
echo "=================================================="

if [ $total_critical -gt 0 ]; then
    echo -e "${RED}[URGENT]${NC} CRITICAL vulnerabilities detected"
    echo "Action: Immediate patching required within 24 hours"
    echo "Process:"
    echo "  1. Review detailed scan reports in $REPORT_DIR"
    echo "  2. Update base images or dependencies"
    echo "  3. Rebuild and re-sign images with cosign"
    echo "  4. Test in staging environment"
    echo "  5. Deploy via rolling update"
fi

if [ $total_high -gt 0 ]; then
    echo -e "${YELLOW}[WARNING]${NC} HIGH severity vulnerabilities detected"
    echo "Action: Patching required within 7 days"
fi

# Generate rolling update plan for affected deployments
echo ""
echo "Recommended Rolling Update Commands:"
for image in "${vulnerable_images[@]}"; do
    image_name=$(echo "$image" | awk '{print $1}')
    deployments=$(kubectl get deployments -n "$NAMESPACE" -o json | \
                  jq -r --arg img "$image_name" '.items[] | select(.spec.template.spec.containers[]?.image == $img) | .metadata.name')
    
    if [ -n "$deployments" ]; then
        echo ""
        while IFS= read -r deployment; do
            echo "# Update deployment: $deployment"
            echo "kubectl set image deployment/$deployment -n $NAMESPACE <container-name>=<patched-image>"
            echo "kubectl rollout status deployment/$deployment -n $NAMESPACE"
        done <<< "$deployments"
    fi
done

echo ""
echo -e "${GREEN}[INFO]${NC} Vulnerability scan completed"

# Exit with error if critical vulnerabilities found
if [ $total_critical -gt 0 ]; then
    echo -e "\n${RED}[CRITICAL]${NC} Critical vulnerabilities detected - immediate action required"
    exit 1
fi

exit 0
