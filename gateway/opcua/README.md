# OPC-UA/Modbus Protocol Gateway

Production-grade industrial protocol gateway for Energy Sector OT systems.

## Features

- **Dual Protocol Support**: OPC-UA and Modbus TCP
- **Security Hardened**:
  - IP filtering and device whitelisting
  - Rate limiting
  - TLS/mTLS support
  - Read-only mode for safety-critical operations
- **Cloud Native**: Kubernetes-ready with health checks and graceful shutdown
- **Observable**: Prometheus metrics, structured JSON logging, audit trails
- **Compliant**: Designed for IEC 62443 and NERC CIP requirements

## Quick Start

### Local Development

```bash
# Install dependencies
pip install -r requirements.txt

# Run gateway
python gateway.py
```

The gateway will start on:
- OPC-UA: `opc.tcp://localhost:4840`
- Modbus TCP: `localhost:502`
- API/Health: `http://localhost:8080`
- Metrics: `http://localhost:9090/metrics`

### Docker

```bash
# Build image
docker build -t opcua-modbus-gateway:v1.0.0 .

# Run container
docker run -p 4840:4840 -p 502:502 -p 8080:8080 -p 9090:9090 \
  -v $(pwd)/config.yaml:/app/config.yaml \
  opcua-modbus-gateway:v1.0.0
```

### Kubernetes

See deployment manifest: `gateway-deployment.yaml`

```bash
kubectl apply -f gateway-deployment.yaml
```

## Configuration

Edit `config.yaml` to customize:

```yaml
server:
  read_only: true  # Disable write operations

security:
  allowed_ips:
    - "10.0.0.0/8"  # Restrict access to internal networks

opcua:
  nodes:
    - id: "Temperature"
      type: "Double"
      writable: false

modbus:
  holding_registers:
    0: 2500  # Temperature * 100
```

## API Endpoints

### Health Checks

- `GET /health` - Overall health status
- `GET /healthz` - Liveness probe
- `GET /ready` - Readiness probe

### Monitoring

- `GET /metrics` - Prometheus metrics
- `GET /api/v1/status` - Gateway status and configuration

## Security

### IP Filtering

Only clients from allowed networks can connect:

```yaml
security:
  allowed_ips:
    - "10.0.0.0/8"
    - "192.168.0.0/16"
```

### Rate Limiting

Prevents DoS attacks:

```yaml
security:
  rate_limit:
    requests_per_minute: 100
    burst: 20
```

### Read-Only Mode

Protects against unauthorized writes:

```yaml
server:
  read_only: true
```

### TLS/mTLS

Enable encryption and mutual authentication:

```yaml
server:
  tls_enabled: true
  tls_cert_path: "/etc/certs/tls.crt"
  tls_key_path: "/etc/certs/tls.key"
```

## Monitoring

### Prometheus Metrics

- `opcua_requests_total{method, status}` - OPC-UA request count
- `modbus_requests_total{function_code, status}` - Modbus request count
- `active_sessions_total{protocol}` - Active protocol sessions
- `request_duration_seconds{protocol, operation}` - Request latency
- `security_events_total{event_type, severity}` - Security incidents
- `rate_limit_hits_total{source_ip}` - Rate limit violations

### Structured Logging

JSON logs for SIEM integration:

```json
{
  "event": "opcua_node_created",
  "timestamp": "2025-01-17T10:30:00.000Z",
  "node_id": "Temperature",
  "type": "Double",
  "writable": false
}
```

## Testing

### OPC-UA Client Test

```python
from opcua import Client

client = Client("opc.tcp://localhost:4840/freeopcua/server/")
client.connect()

# Read temperature node
root = client.get_root_node()
obj = client.get_objects_node()
temp = obj.get_child(["2:GatewayData", "2:Temperature"])
value = temp.get_value()
print(f"Temperature: {value}°C")

client.disconnect()
```

### Modbus Client Test

```python
from pymodbus.client import ModbusTcpClient

client = ModbusTcpClient('localhost', port=502)
client.connect()

# Read holding register 0 (temperature)
result = client.read_holding_registers(0, 1, slave=1)
temp = result.registers[0] / 100.0
print(f"Temperature: {temp}°C")

client.close()
```

### Health Check Test

```bash
# Liveness
curl http://localhost:8080/healthz

# Readiness
curl http://localhost:8080/ready

# Full health status
curl http://localhost:8080/health

# Metrics
curl http://localhost:8080/metrics
```

## Deployment

### Prerequisites

- Kubernetes 1.26+
- Helm 3.12+
- Cert-manager (for TLS certificates)
- Prometheus Operator (for monitoring)

### Helm Installation

```bash
# Add Helm repo (when available)
helm repo add energy-gateway https://charts.energy-platform.local

# Install gateway
helm install ot-gateway energy-gateway/opcua-modbus-gateway \
  --namespace ot-system \
  --values custom-values.yaml
```

## Architecture

```
┌─────────────────────────────────────────────┐
│           OPC-UA/Modbus Gateway             │
├─────────────────────────────────────────────┤
│                                             │
│  ┌──────────────┐      ┌─────────────────┐ │
│  │  OPC-UA      │      │  Modbus TCP     │ │
│  │  Server      │      │  Server         │ │
│  │  :4840       │      │  :502           │ │
│  └──────────────┘      └─────────────────┘ │
│         │                       │           │
│         └───────────┬───────────┘           │
│                     │                       │
│         ┌───────────▼────────────┐          │
│         │   Security Layer       │          │
│         │  - IP Filtering        │          │
│         │  - Rate Limiting       │          │
│         │  - Device Whitelist    │          │
│         └───────────┬────────────┘          │
│                     │                       │
│         ┌───────────▼────────────┐          │
│         │  Protocol Handler      │          │
│         │  - Read/Write Control  │          │
│         │  - Data Validation     │          │
│         └───────────┬────────────┘          │
│                     │                       │
│         ┌───────────▼────────────┐          │
│         │  Backend Connector     │          │
│         │  - Simulator           │          │
│         │  - Real PLC (future)   │          │
│         └────────────────────────┘          │
│                                             │
│  ┌──────────────┐      ┌─────────────────┐ │
│  │  Health API  │      │  Metrics API    │ │
│  │  :8080       │      │  :9090          │ │
│  └──────────────┘      └─────────────────┘ │
└─────────────────────────────────────────────┘
```

## Compliance

This gateway is designed to support:

- **IEC 62443**: Industrial automation and control systems security
  - SL 2 (Security Level 2) compliant with audit logging
  - Network segmentation and access control

- **NERC CIP**: North American Electric Reliability Corporation Critical Infrastructure Protection
  - CIP-005: Electronic Security Perimeter(s)
  - CIP-007: System Security Management

- **NIST Cybersecurity Framework**: Core functions implementation
  - Identify, Protect, Detect, Respond, Recover

## Troubleshooting

### Gateway won't start

Check logs for configuration errors:

```bash
docker logs <container-id>
```

### Connection refused

Verify IP filtering configuration allows your client IP.

### High latency

Check rate limiting settings and Prometheus metrics for bottlenecks.

### OPC-UA certificate errors

Generate valid certificates or disable certificate validation for testing (NOT recommended for production).

## License

Copyright 2025 Energy K8s Platform
Licensed under MIT License

## Support

For issues and questions:
- GitHub: https://github.com/bandidood/energy-k8s-platform
- Documentation: See `docs/` folder
