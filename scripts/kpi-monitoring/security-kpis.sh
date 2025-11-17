#!/bin/bash
# Security KPI Monitoring Script
# Tracks: MTTD, MTTR, signed images %, NetworkPolicy violations, node compliance

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

REPORT_FILE="security-kpi-report-$(date +%Y%m%d-%H%M%S).json"
ELASTICSEARCH_URL="${ELASTICSEARCH_URL:-http://siem.management.svc:9200}"
PROMETHEUS_URL="${PROMETHEUS_URL:-http://prometheus.monitoring.svc:9090}"

echo "=================================================="
echo "        Security KPI Dashboard"
echo "=================================================="
echo "Timestamp: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo ""

# ============================================
# KPI 1: Mean Time to Detect (MTTD)
# ============================================
calculate_mttd() {
    echo -e "${YELLOW}[KPI 1]${NC} Mean Time to Detect (MTTD)"
    
    # Query Falco alerts from last 30 days
    local query='{
      "size": 0,
      "query": {
        "bool": {
          "must": [
            {"range": {"@timestamp": {"gte": "now-30d"}}},
            {"term": {"source": "falco"}}
          ]
        }
      },
      "aggs": {
        "incidents": {
          "terms": {"field": "incident_id.keyword", "size": 1000},
          "aggs": {
            "first_alert": {"min": {"field": "@timestamp"}},
            "first_detection": {"min": {"field": "detection_timestamp"}}
          }
        }
      }
    }'
    
    local response=$(curl -s -X POST "$ELASTICSEARCH_URL/security-*/_search" \
        -H 'Content-Type: application/json' \
        -d "$query" 2>/dev/null || echo '{}')
    
    local total_incidents=$(echo "$response" | jq -r '.aggregations.incidents.buckets | length' 2>/dev/null || echo 0)
    
    if [ "$total_incidents" -gt 0 ]; then
        # Calculate average detection time in minutes
        local avg_mttd=$(echo "$response" | jq -r '
            [.aggregations.incidents.buckets[] | 
            ((.first_detection.value - .first_alert.value) / 60000)] | 
            add / length' 2>/dev/null || echo 0)
        
        echo "  Total Incidents (30d): $total_incidents"
        echo "  Average MTTD: ${avg_mttd} minutes"
        
        if (( $(echo "$avg_mttd < 15" | bc -l) )); then
            echo -e "  Status: ${GREEN}✓ EXCELLENT${NC} (Target: <15 min)"
        elif (( $(echo "$avg_mttd < 30" | bc -l) )); then
            echo -e "  Status: ${YELLOW}⚠ ACCEPTABLE${NC} (Target: <15 min)"
        else
            echo -e "  Status: ${RED}✗ NEEDS IMPROVEMENT${NC} (Target: <15 min)"
        fi
    else
        echo "  No incidents detected in last 30 days"
        avg_mttd=0
    fi
    
    echo "$avg_mttd"
}

# ============================================
# KPI 2: Mean Time to Respond (MTTR)
# ============================================
calculate_mttr() {
    echo -e "\n${YELLOW}[KPI 2]${NC} Mean Time to Respond (MTTR)"
    
    local query='{
      "size": 0,
      "query": {
        "bool": {
          "must": [
            {"range": {"@timestamp": {"gte": "now-30d"}}},
            {"term": {"incident_status": "resolved"}}
          ]
        }
      },
      "aggs": {
        "incidents": {
          "terms": {"field": "incident_id.keyword", "size": 1000},
          "aggs": {
            "first_alert": {"min": {"field": "@timestamp"}},
            "resolution": {"max": {"field": "resolved_timestamp"}}
          }
        }
      }
    }'
    
    local response=$(curl -s -X POST "$ELASTICSEARCH_URL/security-*/_search" \
        -H 'Content-Type: application/json' \
        -d "$query" 2>/dev/null || echo '{}')
    
    local total_resolved=$(echo "$response" | jq -r '.aggregations.incidents.buckets | length' 2>/dev/null || echo 0)
    
    if [ "$total_resolved" -gt 0 ]; then
        local avg_mttr=$(echo "$response" | jq -r '
            [.aggregations.incidents.buckets[] | 
            ((.resolution.value - .first_alert.value) / 60000)] | 
            add / length' 2>/dev/null || echo 0)
        
        echo "  Resolved Incidents (30d): $total_resolved"
        echo "  Average MTTR: ${avg_mttr} minutes"
        
        if (( $(echo "$avg_mttr < 60" | bc -l) )); then
            echo -e "  Status: ${GREEN}✓ EXCELLENT${NC} (Target: <60 min)"
        elif (( $(echo "$avg_mttr < 120" | bc -l) )); then
            echo -e "  Status: ${YELLOW}⚠ ACCEPTABLE${NC} (Target: <60 min)"
        else
            echo -e "  Status: ${RED}✗ NEEDS IMPROVEMENT${NC} (Target: <60 min)"
        fi
    else
        echo "  No resolved incidents in last 30 days"
        avg_mttr=0
    fi
    
    echo "$avg_mttr"
}

# ============================================
# KPI 3: Signed Images Percentage
# ============================================
calculate_signed_images_percentage() {
    echo -e "\n${YELLOW}[KPI 3]${NC} Signed Container Images"
    
    local total_images=0
    local signed_images=0
    
    for namespace in ot-control dmz monitoring; do
        images=$(kubectl get pods -n "$namespace" -o jsonpath='{.items[*].spec.containers[*].image}' 2>/dev/null | tr ' ' '\n' | sort -u)
        
        while IFS= read -r image; do
            if [ -z "$image" ]; then
                continue
            fi
            
            ((total_images++))
            
            # Check if pod has signed label
            if kubectl get pods -n "$namespace" -o json | \
               jq -e --arg img "$image" '.items[] | select(.spec.containers[]?.image == $img) | .metadata.labels["image.signed"] == "true"' &>/dev/null; then
                ((signed_images++))
            fi
        done <<< "$images"
    done
    
    if [ $total_images -gt 0 ]; then
        local percentage=$(awk "BEGIN {printf \"%.2f\", ($signed_images/$total_images)*100}")
        
        echo "  Total Images: $total_images"
        echo "  Signed Images: $signed_images"
        echo "  Percentage: ${percentage}%"
        
        if (( $(echo "$percentage >= 100" | bc -l) )); then
            echo -e "  Status: ${GREEN}✓ COMPLIANT${NC} (Target: 100%)"
        elif (( $(echo "$percentage >= 95" | bc -l) )); then
            echo -e "  Status: ${YELLOW}⚠ NEAR TARGET${NC} (Target: 100%)"
        else
            echo -e "  Status: ${RED}✗ NON-COMPLIANT${NC} (Target: 100%)"
        fi
    else
        percentage=0
        echo "  No images found"
    fi
    
    echo "$percentage"
}

# ============================================
# KPI 4: NetworkPolicy Violations
# ============================================
calculate_network_violations() {
    echo -e "\n${YELLOW}[KPI 4]${NC} NetworkPolicy Violations"
    
    # Query Cilium/Hubble for denied connections in last 24h
    local query='rate(cilium_policy_denied_total[24h])'
    
    local violations=$(curl -s -G "$PROMETHEUS_URL/api/v1/query" \
        --data-urlencode "query=$query" | \
        jq -r '.data.result[0].value[1] // 0' 2>/dev/null || echo 0)
    
    # Get total from last 24h
    local total_violations=$(curl -s "$ELASTICSEARCH_URL/cilium-*/_count" \
        -H 'Content-Type: application/json' \
        -d '{"query":{"bool":{"must":[{"range":{"@timestamp":{"gte":"now-24h"}}},{"term":{"verdict":"DENIED"}}]}}}' | \
        jq -r '.count // 0' 2>/dev/null || echo 0)
    
    echo "  Violations (last 24h): $total_violations"
    echo "  Violations per day: $violations"
    
    if [ "$total_violations" -lt 10 ]; then
        echo -e "  Status: ${GREEN}✓ NORMAL${NC} (Expected: <50/day)"
    elif [ "$total_violations" -lt 50 ]; then
        echo -e "  Status: ${YELLOW}⚠ ELEVATED${NC} (Expected: <50/day)"
    else
        echo -e "  Status: ${RED}✗ HIGH${NC} (Expected: <50/day)"
    fi
    
    echo "$total_violations"
}

# ============================================
# KPI 5: Node Compliance (kube-bench)
# ============================================
calculate_node_compliance() {
    echo -e "\n${YELLOW}[KPI 5]${NC} Node Compliance (CIS Benchmark)"
    
    local total_nodes=$(kubectl get nodes --no-headers | wc -l)
    local compliant_nodes=0
    local total_checks=0
    local passed_checks=0
    
    for node in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
        # Check if node has compliance annotation
        local compliance=$(kubectl get node "$node" -o jsonpath='{.metadata.annotations.kube-bench-score}' 2>/dev/null || echo "0")
        
        if (( $(echo "$compliance >= 90" | bc -l) )); then
            ((compliant_nodes++))
        fi
        
        # Get detailed check results
        local checks=$(kubectl get node "$node" -o jsonpath='{.metadata.annotations.kube-bench-checks}' 2>/dev/null || echo "0/0")
        IFS='/' read -r passed total <<< "$checks"
        
        total_checks=$((total_checks + total))
        passed_checks=$((passed_checks + passed))
    done
    
    local compliance_percentage=$(awk "BEGIN {printf \"%.2f\", ($compliant_nodes/$total_nodes)*100}")
    local checks_percentage=$(awk "BEGIN {printf \"%.2f\", ($passed_checks/$total_checks)*100}")
    
    echo "  Total Nodes: $total_nodes"
    echo "  Compliant Nodes (>90%): $compliant_nodes"
    echo "  Node Compliance: ${compliance_percentage}%"
    echo "  Total Checks Passed: $passed_checks/$total_checks (${checks_percentage}%)"
    
    if (( $(echo "$compliance_percentage >= 100" | bc -l) )); then
        echo -e "  Status: ${GREEN}✓ FULLY COMPLIANT${NC} (Target: 100%)"
    elif (( $(echo "$compliance_percentage >= 90" | bc -l) )); then
        echo -e "  Status: ${YELLOW}⚠ MOSTLY COMPLIANT${NC} (Target: 100%)"
    else
        echo -e "  Status: ${RED}✗ NON-COMPLIANT${NC} (Target: 100%)"
    fi
    
    echo "$compliance_percentage"
}

# ============================================
# KPI 6: Patch Currency
# ============================================
calculate_patch_currency() {
    echo -e "\n${YELLOW}[KPI 6]${NC} Node Patch Currency"
    
    local total_nodes=$(kubectl get nodes --no-headers | wc -l)
    local patched_30d=0
    local patched_90d=0
    local outdated=0
    
    for node in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
        local last_patched=$(kubectl get node "$node" -o jsonpath='{.metadata.annotations.last-patched-date}' 2>/dev/null || echo "")
        
        if [ -n "$last_patched" ]; then
            local days_since=$(( ($(date +%s) - $(date -d "$last_patched" +%s)) / 86400 ))
            
            if [ $days_since -le 30 ]; then
                ((patched_30d++))
            elif [ $days_since -le 90 ]; then
                ((patched_90d++))
            else
                ((outdated++))
            fi
        else
            ((outdated++))
        fi
    done
    
    local current_percentage=$(awk "BEGIN {printf \"%.2f\", ($patched_30d/$total_nodes)*100}")
    
    echo "  Total Nodes: $total_nodes"
    echo "  Patched <30d: $patched_30d"
    echo "  Patched 30-90d: $patched_90d"
    echo "  Outdated (>90d): $outdated"
    echo "  Currency Rate: ${current_percentage}%"
    
    if (( $(echo "$current_percentage >= 80" | bc -l) )); then
        echo -e "  Status: ${GREEN}✓ CURRENT${NC} (Target: >80%)"
    elif (( $(echo "$current_percentage >= 60" | bc -l) )); then
        echo -e "  Status: ${YELLOW}⚠ AGING${NC} (Target: >80%)"
    else
        echo -e "  Status: ${RED}✗ OUTDATED${NC} (Target: >80%)"
    fi
    
    echo "$current_percentage"
}

# Execute all KPI calculations
mttd=$(calculate_mttd)
mttr=$(calculate_mttr)
signed_pct=$(calculate_signed_images_percentage)
violations=$(calculate_network_violations)
compliance=$(calculate_node_compliance)
patch_currency=$(calculate_patch_currency)

# Generate JSON report
cat > "$REPORT_FILE" <<EOF
{
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "kpis": {
    "mean_time_to_detect_minutes": $mttd,
    "mean_time_to_respond_minutes": $mttr,
    "signed_images_percentage": $signed_pct,
    "network_policy_violations_24h": $violations,
    "node_compliance_percentage": $compliance,
    "patch_currency_percentage": $patch_currency
  },
  "targets": {
    "mttd_target_minutes": 15,
    "mttr_target_minutes": 60,
    "signed_images_target": 100,
    "network_violations_target": 50,
    "node_compliance_target": 100,
    "patch_currency_target": 80
  }
}
EOF

# Push metrics to Prometheus Pushgateway
if [ -n "${PROMETHEUS_PUSHGATEWAY:-}" ]; then
    cat <<EOF | curl --data-binary @- "$PROMETHEUS_PUSHGATEWAY/metrics/job/security_kpis"
# HELP security_mttd_minutes Mean Time to Detect in minutes
# TYPE security_mttd_minutes gauge
security_mttd_minutes $mttd
# HELP security_mttr_minutes Mean Time to Respond in minutes
# TYPE security_mttr_minutes gauge
security_mttr_minutes $mttr
# HELP security_signed_images_percentage Percentage of signed images
# TYPE security_signed_images_percentage gauge
security_signed_images_percentage $signed_pct
# HELP security_network_violations_total Network policy violations (24h)
# TYPE security_network_violations_total gauge
security_network_violations_total $violations
# HELP security_node_compliance_percentage Node CIS compliance percentage
# TYPE security_node_compliance_percentage gauge
security_node_compliance_percentage $compliance
# HELP security_patch_currency_percentage Node patch currency percentage
# TYPE security_patch_currency_percentage gauge
security_patch_currency_percentage $patch_currency
EOF
fi

echo ""
echo "=================================================="
echo "Report saved to: $REPORT_FILE"
echo "=================================================="

exit 0
