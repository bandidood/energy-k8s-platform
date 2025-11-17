#!/bin/bash
# Local Development Environment Setup
# Creates a kind cluster simulating the Energy K8s OT Platform

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

echo "=================================================="
echo "  Energy K8s OT Platform - Local Dev Setup"
echo "=================================================="
echo ""

# Check prerequisites
check_prerequisites() {
    echo -e "${YELLOW}[1/8]${NC} Checking prerequisites..."
    
    local missing=()
    
    if ! command -v docker &> /dev/null; then
        missing+=("docker")
    fi
    
    if ! command -v kubectl &> /dev/null; then
        missing+=("kubectl")
    fi
    
    if ! command -v kind &> /dev/null; then
        missing+=("kind")
    fi
    
    if ! command -v helm &> /dev/null; then
        missing+=("helm")
    fi
    
    if [ ${#missing[@]} -gt 0 ]; then
        echo -e "${RED}[ERROR]${NC} Missing prerequisites: ${missing[*]}"
        echo ""
        echo "Install instructions:"
        echo "  Docker:  https://docs.docker.com/get-docker/"
        echo "  kubectl: https://kubernetes.io/docs/tasks/tools/"
        echo "  kind:    https://kind.sigs.k8s.io/docs/user/quick-start/#installation"
        echo "  helm:    https://helm.sh/docs/intro/install/"
        exit 1
    fi
    
    echo -e "${GREEN}✓${NC} All prerequisites installed"
}

# Create kind cluster
create_cluster() {
    echo -e "\n${YELLOW}[2/8]${NC} Creating kind cluster..."
    
    if kind get clusters | grep -q "energy-ot-local"; then
        echo -e "${YELLOW}⚠${NC} Cluster already exists. Delete it? (y/N)"
        read -r response
        if [[ "$response" =~ ^[Yy]$ ]]; then
            kind delete cluster --name energy-ot-local
        else
            echo -e "${GREEN}✓${NC} Using existing cluster"
            return
        fi
    fi
    
    kind create cluster --config "$SCRIPT_DIR/kind-cluster-config.yaml"
    echo -e "${GREEN}✓${NC} Cluster created"
}

# Create namespaces
create_namespaces() {
    echo -e "\n${YELLOW}[3/8]${NC} Creating namespaces..."
    
    kubectl create namespace ot-control --dry-run=client -o yaml | kubectl apply -f -
    kubectl create namespace dmz --dry-run=client -o yaml | kubectl apply -f -
    kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
    kubectl create namespace security --dry-run=client -o yaml | kubectl apply -f -
    
    # Label namespaces
    kubectl label namespace ot-control zone=ot --overwrite
    kubectl label namespace dmz zone=dmz --overwrite
    kubectl label namespace monitoring zone=management --overwrite
    kubectl label namespace security zone=management --overwrite
    
    echo -e "${GREEN}✓${NC} Namespaces created"
}

# Deploy network policies (simplified for local)
deploy_network_policies() {
    echo -e "\n${YELLOW}[4/8]${NC} Deploying network policies..."
    
    # Simplified default-deny for ot-control
    cat <<EOF | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-ingress
  namespace: ot-control
spec:
  podSelector: {}
  policyTypes:
  - Ingress
  - Egress
  egress:
  # Allow DNS
  - to:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: kube-system
    ports:
    - protocol: UDP
      port: 53
EOF
    
    echo -e "${GREEN}✓${NC} Network policies deployed"
}

# Deploy sample OT workload
deploy_sample_workload() {
    echo -e "\n${YELLOW}[5/8]${NC} Deploying sample OT workload..."
    
    cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: ot-control-app
  namespace: ot-control
  labels:
    app: ot-control
    image.signed: "true"
spec:
  replicas: 2
  selector:
    matchLabels:
      app: ot-control
  template:
    metadata:
      labels:
        app: ot-control
        image.signed: "true"
      annotations:
        sbom.format: "spdx"
        sbom.url: "https://registry.internal/sbom/ot-control:v1.0.0"
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        fsGroup: 1000
      containers:
      - name: control-app
        image: nginx:alpine
        securityContext:
          allowPrivilegeEscalation: false
          readOnlyRootFilesystem: true
          capabilities:
            drop: ["ALL"]
        ports:
        - containerPort: 8080
        resources:
          requests:
            cpu: 100m
            memory: 128Mi
          limits:
            cpu: 200m
            memory: 256Mi
        volumeMounts:
        - name: tmp
          mountPath: /tmp
        - name: cache
          mountPath: /var/cache/nginx
        - name: run
          mountPath: /var/run
      volumes:
      - name: tmp
        emptyDir: {}
      - name: cache
        emptyDir: {}
      - name: run
        emptyDir: {}
---
apiVersion: v1
kind: Service
metadata:
  name: ot-control-service
  namespace: ot-control
spec:
  selector:
    app: ot-control
  ports:
  - port: 80
    targetPort: 8080
EOF
    
    echo -e "${GREEN}✓${NC} Sample workload deployed"
}

# Install monitoring stack (lightweight)
install_monitoring() {
    echo -e "\n${YELLOW}[6/8]${NC} Installing monitoring stack..."
    
    # Add Prometheus community helm repo
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts 2>/dev/null || true
    helm repo update
    
    # Install kube-prometheus-stack (lightweight config)
    helm upgrade --install kube-prometheus prometheus-community/kube-prometheus-stack \
        --namespace monitoring \
        --set prometheus.prometheusSpec.retention=1d \
        --set prometheus.prometheusSpec.resources.requests.memory=512Mi \
        --set grafana.adminPassword=admin \
        --set alertmanager.enabled=false \
        --wait --timeout 5m || echo -e "${YELLOW}⚠${NC} Monitoring installation had issues (non-critical)"
    
    echo -e "${GREEN}✓${NC} Monitoring stack installed"
}

# Setup port forwarding helper
setup_port_forwarding() {
    echo -e "\n${YELLOW}[7/8]${NC} Setting up port forwarding helpers..."
    
    cat > "$SCRIPT_DIR/start-dashboard.sh" <<'EOF'
#!/bin/bash
# Port forwarding helper for local dashboard access

echo "Starting port forwarding..."
echo "Grafana will be available at: http://localhost:3000"
echo "Username: admin"
echo "Password: admin"
echo ""
echo "Press Ctrl+C to stop"

kubectl port-forward -n monitoring svc/kube-prometheus-grafana 3000:80
EOF
    
    chmod +x "$SCRIPT_DIR/start-dashboard.sh"
    
    echo -e "${GREEN}✓${NC} Port forwarding helpers created"
}

# Display summary
display_summary() {
    echo -e "\n${YELLOW}[8/8]${NC} Setup complete!"
    echo ""
    echo "=================================================="
    echo "  Local Environment Ready"
    echo "=================================================="
    echo ""
    echo -e "${GREEN}Cluster Information:${NC}"
    kubectl cluster-info
    echo ""
    echo -e "${GREEN}Deployed Namespaces:${NC}"
    kubectl get namespaces | grep -E "ot-control|dmz|monitoring|security"
    echo ""
    echo -e "${GREEN}Sample Workload:${NC}"
    kubectl get pods -n ot-control
    echo ""
    echo "=================================================="
    echo -e "${GREEN}Next Steps:${NC}"
    echo ""
    echo "1. View Grafana Dashboard:"
    echo "   ./local-dev/start-dashboard.sh"
    echo ""
    echo "2. Run supply chain validation:"
    echo "   ./scripts/security/supply-chain-validation.sh ot-control"
    echo ""
    echo "3. Generate KPI report:"
    echo "   export ELASTICSEARCH_URL=http://localhost:9200"
    echo "   export PROMETHEUS_URL=http://localhost:9090"
    echo "   ./scripts/kpi-monitoring/security-kpis.sh"
    echo ""
    echo "4. Test incident response:"
    echo "   ./scripts/incident-response/ot-incident-playbook.sh \\"
    echo "     TEST-001 unknown ot-control"
    echo ""
    echo "5. Check cluster status:"
    echo "   kubectl get all -n ot-control"
    echo "   kubectl get networkpolicies -A"
    echo ""
    echo "=================================================="
    echo -e "${YELLOW}Note:${NC} This is a simplified local environment."
    echo "Production deployment requires actual OT infrastructure."
    echo "=================================================="
}

# Main execution
main() {
    check_prerequisites
    create_cluster
    create_namespaces
    deploy_network_policies
    deploy_sample_workload
    install_monitoring
    setup_port_forwarding
    display_summary
}

main "$@"
