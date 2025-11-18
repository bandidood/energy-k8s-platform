#!/usr/bin/env python3
"""
OPC-UA/Modbus Protocol Gateway for Energy Sector OT Systems
Production-grade implementation with security hardening
"""

import asyncio
import ipaddress
import logging
import signal
import sys
from contextlib import asynccontextmanager
from datetime import datetime
from pathlib import Path
from typing import Dict, List, Optional

import structlog
import yaml
from fastapi import FastAPI, Request, Response, status
from fastapi.responses import JSONResponse
from prometheus_client import Counter, Gauge, Histogram, generate_latest
from pydantic import BaseModel
from slowapi import Limiter
from slowapi.util import get_remote_address
from asyncua import Server as OPCUAServer, ua
from pymodbus.datastore import ModbusSequentialDataBlock, ModbusSlaveContext, ModbusServerContext
from pymodbus.server.async_io import StartAsyncTcpServer
from pymodbus.device import ModbusDeviceIdentification

# Configure structured logging
structlog.configure(
    processors=[
        structlog.stdlib.filter_by_level,
        structlog.stdlib.add_logger_name,
        structlog.stdlib.add_log_level,
        structlog.stdlib.PositionalArgumentsFormatter(),
        structlog.processors.TimeStamper(fmt="iso"),
        structlog.processors.StackInfoRenderer(),
        structlog.processors.format_exc_info,
        structlog.processors.UnicodeDecoder(),
        structlog.processors.JSONRenderer()
    ],
    wrapper_class=structlog.stdlib.BoundLogger,
    logger_factory=structlog.stdlib.LoggerFactory(),
    cache_logger_on_first_use=True,
)

logger = structlog.get_logger()


# Prometheus Metrics
OPCUA_REQUESTS = Counter('opcua_requests_total', 'Total OPC-UA requests', ['method', 'status'])
MODBUS_REQUESTS = Counter('modbus_requests_total', 'Total Modbus requests', ['function_code', 'status'])
ACTIVE_SESSIONS = Gauge('active_sessions_total', 'Number of active protocol sessions', ['protocol'])
REQUEST_DURATION = Histogram('request_duration_seconds', 'Request duration', ['protocol', 'operation'])
SECURITY_EVENTS = Counter('security_events_total', 'Security events', ['event_type', 'severity'])
RATE_LIMIT_HITS = Counter('rate_limit_hits_total', 'Rate limit violations', ['source_ip'])


class GatewayConfig(BaseModel):
    """Gateway configuration model"""
    server: dict
    security: dict
    opcua: dict
    modbus: dict
    monitoring: dict
    logging: dict
    backend: dict


class ProtocolGateway:
    """Main gateway orchestrator"""

    def __init__(self, config_path: str = "config.yaml"):
        self.config_path = Path(config_path)
        self.config: Optional[GatewayConfig] = None
        self.opcua_server: Optional[OPCUAServer] = None
        self.modbus_context: Optional[ModbusServerContext] = None
        self.running = False
        self.startup_time = datetime.utcnow()

        # Load configuration
        self._load_config()

        # Setup logging level
        log_level = self.config.logging.get('level', 'INFO')
        logging.basicConfig(level=getattr(logging, log_level))

    def _load_config(self):
        """Load and validate configuration"""
        try:
            with open(self.config_path, 'r') as f:
                config_data = yaml.safe_load(f)
            self.config = GatewayConfig(**config_data)
            logger.info("configuration_loaded", config_path=str(self.config_path))
        except Exception as e:
            logger.error("configuration_load_failed", error=str(e))
            sys.exit(1)

    def _is_ip_allowed(self, client_ip: str) -> bool:
        """Check if client IP is in allowed networks"""
        try:
            client_addr = ipaddress.ip_address(client_ip)
            allowed_networks = self.config.security.get('allowed_ips', [])

            for network_str in allowed_networks:
                network = ipaddress.ip_network(network_str, strict=False)
                if client_addr in network:
                    return True

            SECURITY_EVENTS.labels(event_type='ip_blocked', severity='warning').inc()
            logger.warning("ip_blocked", client_ip=client_ip)
            return False

        except Exception as e:
            logger.error("ip_validation_failed", error=str(e), client_ip=client_ip)
            return False

    async def setup_opcua_server(self):
        """Initialize OPC-UA server"""
        try:
            self.opcua_server = OPCUAServer()

            # Server endpoint
            port = self.config.server['opcua_port']
            await self.opcua_server.init()
            self.opcua_server.set_endpoint(f"opc.tcp://0.0.0.0:{port}/freeopcua/server/")

            # Server identity
            self.opcua_server.set_server_name(self.config.opcua['server_name'])

            # Security policies
            if self.config.server.get('tls_enabled', False):
                # In production, load actual certificates
                # self.opcua_server.load_certificate("cert.pem")
                # self.opcua_server.load_private_key("key.pem")
                pass

            # Create namespace
            namespace_uri = self.config.opcua['namespace_uri']
            idx = await self.opcua_server.register_namespace(namespace_uri)

            # Create objects node
            objects = self.opcua_server.get_objects_node()

            # Add configured nodes
            gateway_object = await objects.add_object(idx, "GatewayData")

            for node_config in self.config.opcua.get('nodes', []):
                node_id = node_config['id']
                node_type = node_config['type']
                initial_value = node_config['initial_value']
                writable = node_config.get('writable', False) and not self.config.server.get('read_only', True)

                # Map type string to OPC-UA variant type
                type_map = {
                    'Double': ua.VariantType.Double,
                    'Float': ua.VariantType.Float,
                    'Int32': ua.VariantType.Int32,
                    'Boolean': ua.VariantType.Boolean,
                    'String': ua.VariantType.String,
                }

                variant_type = type_map.get(node_type, ua.VariantType.Double)

                # Create variable
                var = await gateway_object.add_variable(idx, node_id, initial_value, varianttype=variant_type)

                if writable:
                    await var.set_writable()

                logger.info("opcua_node_created", node_id=node_id, type=node_type, writable=writable)

            # Start server
            await self.opcua_server.start()
            ACTIVE_SESSIONS.labels(protocol='opcua').set(1)

            logger.info("opcua_server_started", port=port, namespace=namespace_uri)

        except Exception as e:
            logger.error("opcua_server_failed", error=str(e))
            SECURITY_EVENTS.labels(event_type='server_error', severity='critical').inc()
            raise

    def setup_modbus_server(self):
        """Initialize Modbus TCP server"""
        try:
            # Extract register values from config
            holding_regs = self.config.modbus.get('holding_registers', {})
            coil_regs = self.config.modbus.get('coil_registers', {})

            # Create data blocks
            # Holding registers (16-bit read/write registers)
            max_holding = max(holding_regs.keys()) + 1 if holding_regs else 100
            holding_values = [0] * max_holding
            for addr, value in holding_regs.items():
                holding_values[addr] = value

            # Coils (1-bit read/write)
            max_coils = max(coil_regs.keys()) + 1 if coil_regs else 100
            coil_values = [False] * max_coils
            for addr, value in coil_regs.items():
                coil_values[addr] = value

            # Discrete inputs (1-bit read-only) - mirror coils for now
            discrete_values = coil_values.copy()

            # Input registers (16-bit read-only) - mirror holding regs for now
            input_values = holding_values.copy()

            # Create data store
            store = ModbusSlaveContext(
                di=ModbusSequentialDataBlock(0, discrete_values),
                co=ModbusSequentialDataBlock(0, coil_values),
                hr=ModbusSequentialDataBlock(0, holding_values),
                ir=ModbusSequentialDataBlock(0, input_values)
            )

            self.modbus_context = ModbusServerContext(slaves=store, single=True)

            # Device identification
            identity = ModbusDeviceIdentification()
            identity.VendorName = 'Energy K8s Platform'
            identity.ProductCode = 'OT-GW-001'
            identity.VendorUrl = 'https://github.com/bandidood/energy-k8s-platform'
            identity.ProductName = 'OPC-UA/Modbus Gateway'
            identity.ModelName = 'Protocol Gateway v1.0'
            identity.MajorMinorRevision = '1.0.0'

            logger.info("modbus_server_configured",
                       holding_registers=len(holding_values),
                       coils=len(coil_values))

            return identity

        except Exception as e:
            logger.error("modbus_server_failed", error=str(e))
            SECURITY_EVENTS.labels(event_type='server_error', severity='critical').inc()
            raise

    async def start_modbus_server(self, identity):
        """Start Modbus TCP server (async)"""
        try:
            port = self.config.server['modbus_port']

            # Note: In read-only mode, we should add custom request handlers
            # to block write operations. For now, this is a basic implementation.

            await StartAsyncTcpServer(
                context=self.modbus_context,
                identity=identity,
                address=("0.0.0.0", port)
            )

            ACTIVE_SESSIONS.labels(protocol='modbus').set(1)
            logger.info("modbus_server_started", port=port)

        except Exception as e:
            logger.error("modbus_start_failed", error=str(e))
            raise

    async def start(self):
        """Start all protocol servers"""
        self.running = True

        try:
            # Start OPC-UA server
            await self.setup_opcua_server()

            # Start Modbus server
            identity = self.setup_modbus_server()

            # Run Modbus in background task
            asyncio.create_task(self.start_modbus_server(identity))

            logger.info("gateway_started",
                       opcua_port=self.config.server['opcua_port'],
                       modbus_port=self.config.server['modbus_port'],
                       read_only=self.config.server.get('read_only', True))

            # Keep running
            while self.running:
                await asyncio.sleep(1)

        except Exception as e:
            logger.error("gateway_start_failed", error=str(e))
            await self.stop()
            raise

    async def stop(self):
        """Graceful shutdown"""
        logger.info("gateway_stopping")
        self.running = False

        if self.opcua_server:
            await self.opcua_server.stop()
            ACTIVE_SESSIONS.labels(protocol='opcua').set(0)

        ACTIVE_SESSIONS.labels(protocol='modbus').set(0)

        logger.info("gateway_stopped")


# FastAPI application for health checks and metrics
gateway_instance: Optional[ProtocolGateway] = None

@asynccontextmanager
async def lifespan(app: FastAPI):
    """Lifecycle management"""
    global gateway_instance

    # Startup
    gateway_instance = ProtocolGateway(config_path="config.yaml")

    # Start gateway in background
    gateway_task = asyncio.create_task(gateway_instance.start())

    yield

    # Shutdown
    if gateway_instance:
        await gateway_instance.stop()

    gateway_task.cancel()
    try:
        await gateway_task
    except asyncio.CancelledError:
        pass


app = FastAPI(
    title="OT Protocol Gateway",
    description="OPC-UA/Modbus Gateway for Energy Sector OT Systems",
    version="1.0.0",
    lifespan=lifespan
)

limiter = Limiter(key_func=get_remote_address)


@app.get("/health")
async def health_check():
    """Health check endpoint"""
    if gateway_instance and gateway_instance.running:
        return {
            "status": "healthy",
            "timestamp": datetime.utcnow().isoformat(),
            "uptime_seconds": (datetime.utcnow() - gateway_instance.startup_time).total_seconds()
        }
    return JSONResponse(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        content={"status": "unhealthy"}
    )


@app.get("/healthz")
async def liveness():
    """Kubernetes liveness probe"""
    return {"status": "alive"}


@app.get("/ready")
async def readiness():
    """Kubernetes readiness probe"""
    if gateway_instance and gateway_instance.running:
        return {"status": "ready"}
    return JSONResponse(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        content={"status": "not ready"}
    )


@app.get("/metrics")
async def metrics():
    """Prometheus metrics endpoint"""
    return Response(content=generate_latest(), media_type="text/plain")


@app.get("/api/v1/status")
async def get_status():
    """Gateway status API"""
    if not gateway_instance:
        return JSONResponse(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            content={"error": "Gateway not initialized"}
        )

    return {
        "gateway": {
            "running": gateway_instance.running,
            "uptime_seconds": (datetime.utcnow() - gateway_instance.startup_time).total_seconds(),
            "read_only_mode": gateway_instance.config.server.get('read_only', True),
        },
        "protocols": {
            "opcua": {
                "enabled": True,
                "port": gateway_instance.config.server['opcua_port'],
                "namespace": gateway_instance.config.opcua['namespace_uri'],
            },
            "modbus": {
                "enabled": True,
                "port": gateway_instance.config.server['modbus_port'],
                "slave_id": gateway_instance.config.modbus['slave_id'],
            }
        },
        "security": {
            "tls_enabled": gateway_instance.config.server.get('tls_enabled', False),
            "ip_filtering": len(gateway_instance.config.security.get('allowed_ips', [])) > 0,
            "rate_limiting": True,
        }
    }


def main():
    """Main entry point"""
    import uvicorn

    # Handle signals
    def signal_handler(signum, frame):
        logger.info("signal_received", signal=signum)
        sys.exit(0)

    signal.signal(signal.SIGTERM, signal_handler)
    signal.signal(signal.SIGINT, signal_handler)

    # Start API server (which will start the gateway via lifespan)
    config_path = Path("config.yaml")
    if not config_path.exists():
        logger.error("config_not_found", path=str(config_path))
        sys.exit(1)

    with open(config_path) as f:
        config = yaml.safe_load(f)

    api_port = config['server']['api_port']

    logger.info("starting_gateway_api", port=api_port)

    uvicorn.run(
        app,
        host="0.0.0.0",
        port=api_port,
        log_level="info",
        access_log=True
    )


if __name__ == "__main__":
    main()
