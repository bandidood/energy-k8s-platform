# OT Gateway Helm Chart

Production-grade Helm chart for deploying the OPC-UA/Modbus Protocol Gateway in Kubernetes.

## Prerequisites

- Kubernetes 1.26+
- Helm 3.12+
- cert-manager (optional, for automatic TLS certificate management)
- Prometheus Operator (optional, for ServiceMonitor)
- Istio (optional, for service mesh integration)

## Installation

### Quick Start

```bash
# Add Helm repository (when available)
helm repo add energy-gateway https://charts.energy-platform.local
helm repo update

# Install with default values
helm install ot-gateway energy-gateway/ot-gateway \
  --namespace ot-system \
  --create-namespace
```

### Custom Installation

```bash
# Install with custom values
helm install ot-gateway ./helm/ot-gateway \
  --namespace ot-system \
  --create-namespace \
  --values custom-values.yaml
```

### Development Installation

```bash
# Install in development mode
helm install ot-gateway ./helm/ot-gateway \
  --namespace ot-dev \
  --create-namespace \
  --set replicaCount=1 \
  --set gateway.config.logging.level=DEBUG \
  --set persistence.enabled=false
```

## Configuration

### Key Parameters

| Parameter | Description | Default |
|-----------|-------------|---------|
| `replicaCount` | Number of gateway replicas | `3` |
| `image.repository` | Container image repository | `registry.internal/opcua-gateway` |
| `image.tag` | Container image tag | `v1.2.0` |
| `gateway.config.server.read_only` | Enable read-only mode | `true` |
| `gateway.config.security.allowed_ips` | Allowed IP networks | `["10.0.0.0/8", "192.168.0.0/16"]` |
| `resources.limits.cpu` | CPU limit | `500m` |
| `resources.limits.memory` | Memory limit | `512Mi` |
| `tls.enabled` | Enable TLS | `true` |
| `networkPolicy.enabled` | Enable NetworkPolicy | `true` |
| `serviceMonitor.enabled` | Enable Prometheus ServiceMonitor | `true` |

### Example: Custom Values

Create `custom-values.yaml`:

```yaml
replicaCount: 5

resources:
  limits:
    cpu: 1000m
    memory: 1Gi
  requests:
    cpu: 500m
    memory: 512Mi

gateway:
  config:
    security:
      allowed_ips:
        - "10.0.0.0/8"
      rate_limit:
        requests_per_minute: 200
        burst: 40

persistence:
  enabled: true
  size: 5Gi

istio:
  enabled: true
```

Install with:

```bash
helm install ot-gateway ./helm/ot-gateway \
  --namespace ot-system \
  --values custom-values.yaml
```

## Upgrading

```bash
# Upgrade to new version
helm upgrade ot-gateway ./helm/ot-gateway \
  --namespace ot-system \
  --values custom-values.yaml

# Rollback if needed
helm rollback ot-gateway --namespace ot-system
```

## Uninstallation

```bash
helm uninstall ot-gateway --namespace ot-system
```

## TLS Configuration

### Option 1: cert-manager (Recommended)

```yaml
tls:
  enabled: true
  certManager:
    enabled: true
    issuer: "ca-issuer"
    kind: "ClusterIssuer"
```

### Option 2: Manual Certificates

```bash
# Create TLS secret
kubectl create secret tls ot-gateway-tls \
  --cert=tls.crt \
  --key=tls.key \
  --namespace ot-system

# Disable cert-manager in values
tls:
  enabled: true
  certManager:
    enabled: false
```

## Network Security

### NetworkPolicy

The chart includes a NetworkPolicy that restricts traffic to only authorized sources:

```yaml
networkPolicy:
  enabled: true
  ingress:
    - from:
        - podSelector:
            matchLabels:
              app: plc-controller
      ports:
        - protocol: TCP
          port: 4840
```

### Istio Service Mesh

Enable strict mTLS with Istio:

```yaml
istio:
  enabled: true
  mtls:
    mode: STRICT
```

## Monitoring

### Prometheus Metrics

The gateway exposes metrics on port 9090:

- `opcua_requests_total`
- `modbus_requests_total`
- `active_sessions_total`
- `request_duration_seconds`
- `security_events_total`

### ServiceMonitor

Automatically scraped by Prometheus Operator:

```yaml
serviceMonitor:
  enabled: true
  interval: 30s
  labels:
    prometheus: kube-prometheus
```

### Grafana Dashboards

Import dashboards from `/monitoring/grafana/`:
- `ot-gateway-dashboard.json`
- `security-kpi-dashboard.json`

## High Availability

### Pod Anti-Affinity

Replicas are spread across nodes:

```yaml
affinity:
  podAntiAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:
      - labelSelector:
          matchExpressions:
            - key: app.kubernetes.io/name
              operator: In
              values:
                - ot-gateway
        topologyKey: kubernetes.io/hostname
```

### Pod Disruption Budget

Ensures minimum availability during updates:

```yaml
podDisruptionBudget:
  enabled: true
  minAvailable: 2
```

## Security Best Practices

1. **Run as non-root**: Pod security context enforces non-root user
2. **Read-only filesystem**: Container filesystem is read-only
3. **Drop capabilities**: All Linux capabilities dropped
4. **Seccomp profile**: Runtime/Default profile enabled
5. **Network isolation**: NetworkPolicy enforces zero-trust
6. **TLS everywhere**: mTLS with Istio or cert-manager
7. **IP filtering**: Only allowed networks can connect
8. **Rate limiting**: Prevents DoS attacks

## Troubleshooting

### Pod not starting

```bash
# Check pod status
kubectl get pods -n ot-system

# View logs
kubectl logs -n ot-system -l app.kubernetes.io/name=ot-gateway

# Describe pod for events
kubectl describe pod -n ot-system <pod-name>
```

### Connection refused

```bash
# Check service
kubectl get svc -n ot-system

# Test connectivity
kubectl run -it --rm debug --image=busybox --restart=Never -- \
  nc -vz ot-gateway.ot-system.svc.cluster.local 4840
```

### TLS certificate errors

```bash
# Check certificate
kubectl get certificate -n ot-system

# View certificate details
kubectl describe certificate ot-gateway-tls -n ot-system

# Check secret
kubectl get secret ot-gateway-tls -n ot-system -o yaml
```

## Contributing

See main repository for contribution guidelines.

## License

Copyright 2025 Energy K8s Platform
Licensed under MIT License
