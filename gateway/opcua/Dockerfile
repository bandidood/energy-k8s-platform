# Multi-stage Dockerfile for OPC-UA/Modbus Gateway
# Security-hardened production image

# Stage 1: Builder
FROM python:3.11-slim as builder

WORKDIR /build

# Install build dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc \
    g++ \
    make \
    libffi-dev \
    libssl-dev \
    && rm -rf /var/lib/apt/lists/*

# Copy requirements and install dependencies
COPY requirements.txt .
RUN pip install --no-cache-dir --user -r requirements.txt

# Stage 2: Runtime
FROM python:3.11-slim

# Security: Create non-root user
RUN groupadd -r gateway && useradd -r -g gateway gateway

WORKDIR /app

# Copy Python dependencies from builder
COPY --from=builder /root/.local /home/gateway/.local

# Copy application code
COPY gateway.py config.yaml ./

# Set ownership
RUN chown -R gateway:gateway /app

# Create directories for logs and certs
RUN mkdir -p /var/log/gateway /etc/certs && \
    chown -R gateway:gateway /var/log/gateway /etc/certs

# Security: Set read-only filesystem (except logs)
VOLUME ["/var/log/gateway", "/etc/certs"]

# Switch to non-root user
USER gateway

# Set PATH for user-installed packages
ENV PATH=/home/gateway/.local/bin:$PATH

# Expose ports
# 4840: OPC-UA
# 502: Modbus TCP
# 8080: API/Health checks
# 9090: Prometheus metrics
EXPOSE 4840 502 8080 9090

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8080/healthz')"

# Run gateway
CMD ["python", "gateway.py"]
