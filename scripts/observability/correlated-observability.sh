#!/bin/bash
# Correlated Observability Script
# Correlates logs (SIEM), traces (Jaeger), metrics (Prometheus) for comprehensive visibility

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

# Configuration
ELASTICSEARCH_URL="${ELASTICSEARCH_URL:-http://siem.management.svc:9200}"
PROMETHEUS_URL="${PROMETHEUS_URL:-http://prometheus.monitoring.svc:9090}"
JAEGER_URL="${JAEGER_URL:-http://jaeger.monitoring.svc:16686}"
GRAFANA_URL="${GRAFANA_URL:-http://grafana.monitoring.svc:3000}"

NAMESPACE="${1:-ot-control}"
TIME_RANGE="${2:-1h}"
QUERY_TYPE="${3:-full}"  # full, logs, metrics, traces

OUTPUT_FILE="observability-report-$(date +%Y%m%d-%H%M%S).html"

echo "=================================================="
echo "  Correlated Observability Dashboard"
echo "=================================================="
echo "Namespace: $NAMESPACE"
echo "Time Range: $TIME_RANGE"
echo "Query Type: $QUERY_TYPE"
echo "=================================================="

# HTML report header
cat > "$OUTPUT_FILE" <<'EOF'
<!DOCTYPE html>
<html>
<head>
    <title>Correlated Observability Report</title>
    <style>
        body { font-family: Arial, sans-serif; margin: 20px; background: #f5f5f5; }
        .header { background: #2c3e50; color: white; padding: 20px; border-radius: 5px; }
        .section { background: white; margin: 20px 0; padding: 20px; border-radius: 5px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
        .metric { display: inline-block; margin: 10px; padding: 15px; background: #ecf0f1; border-radius: 5px; }
        .critical { color: #e74c3c; font-weight: bold; }
        .warning { color: #f39c12; font-weight: bold; }
        .success { color: #27ae60; font-weight: bold; }
        table { width: 100%; border-collapse: collapse; }
        th, td { padding: 10px; text-align: left; border-bottom: 1px solid #ddd; }
        th { background: #34495e; color: white; }
        .trace-id { font-family: monospace; background: #ecf0f1; padding: 2px 5px; border-radius: 3px; }
    </style>
</head>
<body>
EOF

cat >> "$OUTPUT_FILE" <<EOF
<div class="header">
    <h1>Correlated Observability Report</h1>
    <p><strong>Namespace:</strong> $NAMESPACE | <strong>Time Range:</strong> $TIME_RANGE | <strong>Generated:</strong> $(date)</p>
</div>
EOF

# ============================================
# SECTION 1: METRICS (Prometheus)
# ============================================
if [ "$QUERY_TYPE" == "full" ] || [ "$QUERY_TYPE" == "metrics" ]; then
    echo -e "\n${YELLOW}[METRICS]${NC} Collecting Prometheus metrics"
    
    cat >> "$OUTPUT_FILE" <<EOF
<div class="section">
    <h2>📊 Metrics Overview (Prometheus)</h2>
EOF
    
    # Query key metrics
    # CPU Usage
    cpu_query="sum(rate(container_cpu_usage_seconds_total{namespace=\"$NAMESPACE\"}[$TIME_RANGE])) by (pod)"
    cpu_data=$(curl -s -G "$PROMETHEUS_URL/api/v1/query" --data-urlencode "query=$cpu_query" | jq -r '.data.result')
    
    # Memory Usage
    mem_query="sum(container_memory_working_set_bytes{namespace=\"$NAMESPACE\"}) by (pod)"
    mem_data=$(curl -s -G "$PROMETHEUS_URL/api/v1/query" --data-urlencode "query=$mem_query" | jq -r '.data.result')
    
    # Network Policy Violations
    netpol_query="sum(increase(cilium_policy_denied_total{namespace=\"$NAMESPACE\"}[$TIME_RANGE]))"
    netpol_violations=$(curl -s -G "$PROMETHEUS_URL/api/v1/query" --data-urlencode "query=$netpol_query" | jq -r '.data.result[0].value[1] // 0')
    
    # Pod Restart Count
    restart_query="sum(kube_pod_container_status_restarts_total{namespace=\"$NAMESPACE\"})"
    restart_count=$(curl -s -G "$PROMETHEUS_URL/api/v1/query" --data-urlencode "query=$restart_query" | jq -r '.data.result[0].value[1] // 0')
    
    # HTTP Error Rate
    error_query="sum(rate(istio_requests_total{namespace=\"$NAMESPACE\",response_code=~\"5..\"}[$TIME_RANGE]))"
    error_rate=$(curl -s -G "$PROMETHEUS_URL/api/v1/query" --data-urlencode "query=$error_query" | jq -r '.data.result[0].value[1] // 0')
    
    cat >> "$OUTPUT_FILE" <<EOF
    <div class="metric">
        <h3>Network Policy Violations</h3>
        <p class="$([ $(echo "$netpol_violations > 50" | bc -l) -eq 1 ] && echo "critical" || echo "success")">$netpol_violations</p>
    </div>
    <div class="metric">
        <h3>Pod Restarts</h3>
        <p class="$([ $(echo "$restart_count > 5" | bc -l) -eq 1 ] && echo "warning" || echo "success")">$restart_count</p>
    </div>
    <div class="metric">
        <h3>HTTP 5xx Error Rate</h3>
        <p class="$([ $(echo "$error_rate > 0.01" | bc -l) -eq 1 ] && echo "warning" || echo "success")">$(printf "%.4f" $error_rate)</p>
    </div>
    
    <h3>Resource Usage by Pod</h3>
    <table>
        <tr><th>Pod</th><th>CPU (cores)</th><th>Memory (bytes)</th></tr>
EOF
    
    # Combine CPU and memory data
    echo "$cpu_data" | jq -r '.[] | "<tr><td>\(.metric.pod)</td><td>\(.value[1])</td><td>-</td></tr>"' >> "$OUTPUT_FILE"
    
    cat >> "$OUTPUT_FILE" <<EOF
    </table>
</div>
EOF
fi

# ============================================
# SECTION 2: LOGS (Elasticsearch/SIEM)
# ============================================
if [ "$QUERY_TYPE" == "full" ] || [ "$QUERY_TYPE" == "logs" ]; then
    echo -e "\n${YELLOW}[LOGS]${NC} Collecting logs from SIEM"
    
    cat >> "$OUTPUT_FILE" <<EOF
<div class="section">
    <h2>📝 Logs Analysis (Elasticsearch)</h2>
EOF
    
    # Query for errors
    error_logs=$(curl -s -X POST "$ELASTICSEARCH_URL/logs-*/_search" \
        -H 'Content-Type: application/json' \
        -d "{
            \"size\": 50,
            \"query\": {
                \"bool\": {
                    \"must\": [
                        {\"range\": {\"@timestamp\": {\"gte\": \"now-$TIME_RANGE\"}}},
                        {\"term\": {\"kubernetes.namespace\": \"$NAMESPACE\"}},
                        {\"match\": {\"level\": \"ERROR\"}}
                    ]
                }
            },
            \"sort\": [{\"@timestamp\": \"desc\"}]
        }" | jq -r '.hits.hits')
    
    error_count=$(echo "$error_logs" | jq -r 'length')
    
    # Query for Falco alerts
    falco_alerts=$(curl -s -X POST "$ELASTICSEARCH_URL/security-*/_search" \
        -H 'Content-Type: application/json' \
        -d "{
            \"size\": 20,
            \"query\": {
                \"bool\": {
                    \"must\": [
                        {\"range\": {\"@timestamp\": {\"gte\": \"now-$TIME_RANGE\"}}},
                        {\"term\": {\"source\": \"falco\"}},
                        {\"term\": {\"namespace\": \"$NAMESPACE\"}}
                    ]
                }
            },
            \"sort\": [{\"@timestamp\": \"desc\"}]
        }" | jq -r '.hits.hits')
    
    alert_count=$(echo "$falco_alerts" | jq -r 'length')
    
    cat >> "$OUTPUT_FILE" <<EOF
    <h3>Summary</h3>
    <p>Error logs: <span class="$([ $error_count -gt 10 ] && echo "critical" || echo "success")">$error_count</span></p>
    <p>Security alerts (Falco): <span class="$([ $alert_count -gt 0 ] && echo "critical" || echo "success")">$alert_count</span></p>
    
    <h3>Recent Error Logs</h3>
    <table>
        <tr><th>Timestamp</th><th>Pod</th><th>Message</th><th>Trace ID</th></tr>
EOF
    
    echo "$error_logs" | jq -r '.[] | 
        "<tr><td>\(._source["@timestamp"])</td>
        <td>\(._source.kubernetes.pod_name // "N/A")</td>
        <td>\(._source.message[0:100] // "N/A")</td>
        <td><span class=\"trace-id\">\(._source.trace_id // "N/A")</span></td></tr>"' >> "$OUTPUT_FILE"
    
    cat >> "$OUTPUT_FILE" <<EOF
    </table>
    
    <h3>Security Alerts (Falco)</h3>
    <table>
        <tr><th>Timestamp</th><th>Rule</th><th>Priority</th><th>Output</th></tr>
EOF
    
    echo "$falco_alerts" | jq -r '.[] | 
        "<tr><td>\(._source["@timestamp"])</td>
        <td>\(._source.rule // "N/A")</td>
        <td class=\"critical\">\(._source.priority // "N/A")</td>
        <td>\(._source.output[0:150] // "N/A")</td></tr>"' >> "$OUTPUT_FILE"
    
    cat >> "$OUTPUT_FILE" <<EOF
    </table>
</div>
EOF
fi

# ============================================
# SECTION 3: DISTRIBUTED TRACES (Jaeger)
# ============================================
if [ "$QUERY_TYPE" == "full" ] || [ "$QUERY_TYPE" == "traces" ]; then
    echo -e "\n${YELLOW}[TRACES]${NC} Collecting distributed traces from Jaeger"
    
    cat >> "$OUTPUT_FILE" <<EOF
<div class="section">
    <h2>🔍 Distributed Traces (Jaeger)</h2>
EOF
    
    # Convert time range to microseconds
    lookback_ms=$((3600 * 1000000))  # 1 hour in microseconds
    
    # Query Jaeger for traces
    traces=$(curl -s "$JAEGER_URL/api/traces?service=$NAMESPACE&lookback=${lookback_ms}us&limit=50" | jq -r '.data')
    
    if [ "$traces" != "null" ] && [ -n "$traces" ]; then
        trace_count=$(echo "$traces" | jq -r 'length')
        
        # Find slow traces (>1s)
        slow_traces=$(echo "$traces" | jq -r '[.[] | select(.spans[0].duration > 1000000)]')
        slow_count=$(echo "$slow_traces" | jq -r 'length')
        
        # Find error traces
        error_traces=$(echo "$traces" | jq -r '[.[] | select(.spans[] | .tags[]? | select(.key == "error" and .value == true))]')
        error_trace_count=$(echo "$error_traces" | jq -r 'length')
        
        cat >> "$OUTPUT_FILE" <<EOF
    <h3>Summary</h3>
    <p>Total Traces: $trace_count</p>
    <p>Slow Traces (>1s): <span class="$([ $slow_count -gt 5 ] && echo "warning" || echo "success")">$slow_count</span></p>
    <p>Error Traces: <span class="$([ $error_trace_count -gt 0 ] && echo "critical" || echo "success")">$error_trace_count</span></p>
    
    <h3>Slow Traces</h3>
    <table>
        <tr><th>Trace ID</th><th>Operation</th><th>Duration (ms)</th><th>Spans</th></tr>
EOF
        
        echo "$slow_traces" | jq -r '.[] | 
            "<tr><td class=\"trace-id\">\(.traceID)</td>
            <td>\(.spans[0].operationName)</td>
            <td class=\"warning\">\((.spans[0].duration / 1000) | floor)</td>
            <td>\(.spans | length)</td></tr>"' >> "$OUTPUT_FILE"
        
        cat >> "$OUTPUT_FILE" <<EOF
    </table>
EOF
    else
        cat >> "$OUTPUT_FILE" <<EOF
    <p>No trace data available for namespace: $NAMESPACE</p>
EOF
    fi
    
    cat >> "$OUTPUT_FILE" <<EOF
</div>
EOF
fi

# ============================================
# SECTION 4: CORRELATION & INSIGHTS
# ============================================
if [ "$QUERY_TYPE" == "full" ]; then
    echo -e "\n${YELLOW}[CORRELATION]${NC} Generating correlation insights"
    
    cat >> "$OUTPUT_FILE" <<EOF
<div class="section">
    <h2>🔗 Correlated Insights</h2>
    <h3>Anomalies & Recommendations</h3>
    <ul>
EOF
    
    # Check for correlated issues
    if [ $(echo "$netpol_violations > 50" | bc -l) -eq 1 ]; then
        cat >> "$OUTPUT_FILE" <<EOF
        <li class="critical">HIGH NETWORK POLICY VIOLATIONS detected. Review network-policies/ configuration.</li>
EOF
    fi
    
    if [ $(echo "$restart_count > 5" | bc -l) -eq 1 ]; then
        cat >> "$OUTPUT_FILE" <<EOF
        <li class="warning">Multiple pod restarts detected. Check pod logs for crash patterns.</li>
EOF
    fi
    
    if [ $error_count -gt 10 ]; then
        cat >> "$OUTPUT_FILE" <<EOF
        <li class="warning">High error log volume ($error_count). Correlate with trace IDs for root cause analysis.</li>
EOF
    fi
    
    if [ $alert_count -gt 0 ]; then
        cat >> "$OUTPUT_FILE" <<EOF
        <li class="critical">Falco security alerts detected ($alert_count). Immediate investigation required.</li>
EOF
    fi
    
    cat >> "$OUTPUT_FILE" <<EOF
    </ul>
    
    <h3>Dashboards & Links</h3>
    <ul>
        <li><a href="$GRAFANA_URL/d/kubernetes-cluster/kubernetes-cluster?var-namespace=$NAMESPACE">Grafana: Cluster Dashboard</a></li>
        <li><a href="$PROMETHEUS_URL/graph">Prometheus: Query Interface</a></li>
        <li><a href="$JAEGER_URL/search?service=$NAMESPACE">Jaeger: Trace Search</a></li>
        <li><a href="$ELASTICSEARCH_URL/_plugin/kibana">Kibana: Log Analysis</a></li>
    </ul>
</div>
EOF
fi

# Close HTML
cat >> "$OUTPUT_FILE" <<EOF
</body>
</html>
EOF

echo ""
echo "=================================================="
echo "Report generated: $OUTPUT_FILE"
echo "=================================================="
echo ""
echo -e "${GREEN}Summary:${NC}"
[ "$QUERY_TYPE" == "full" ] || [ "$QUERY_TYPE" == "metrics" ] && echo "  Network Violations: $netpol_violations"
[ "$QUERY_TYPE" == "full" ] || [ "$QUERY_TYPE" == "logs" ] && echo "  Error Logs: $error_count"
[ "$QUERY_TYPE" == "full" ] || [ "$QUERY_TYPE" == "logs" ] && echo "  Security Alerts: $alert_count"

echo ""
echo "Open report with: open $OUTPUT_FILE (macOS) or xdg-open $OUTPUT_FILE (Linux)"

exit 0
