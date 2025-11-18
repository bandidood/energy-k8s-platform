#!/usr/bin/env python3
"""
Unit tests for OPC-UA/Modbus Gateway
Run with: pytest test_gateway.py -v
"""

import pytest
import asyncio
from pathlib import Path
from unittest.mock import Mock, patch, MagicMock
import yaml

from gateway import ProtocolGateway, GatewayConfig


@pytest.fixture
def sample_config():
    """Sample configuration for testing"""
    return {
        'server': {
            'host': '0.0.0.0',
            'opcua_port': 4840,
            'modbus_port': 502,
            'api_port': 8080,
            'tls_enabled': False,
            'read_only': True,
        },
        'security': {
            'allowed_ips': ['10.0.0.0/8', '192.168.0.0/16'],
            'allowed_devices': ['test-device'],
            'rate_limit': {
                'requests_per_minute': 100,
                'burst': 20,
            },
            'max_concurrent_sessions': 50,
            'session_timeout_seconds': 300,
        },
        'opcua': {
            'server_name': 'Test Gateway',
            'namespace_uri': 'urn:test:gateway',
            'security_policies': ['Basic256Sha256'],
            'require_authentication': True,
            'certificate_validation': 'strict',
            'nodes': [
                {
                    'id': 'Temperature',
                    'type': 'Double',
                    'writable': False,
                    'initial_value': 25.0,
                },
                {
                    'id': 'Pressure',
                    'type': 'Double',
                    'writable': False,
                    'initial_value': 101.3,
                },
            ],
        },
        'modbus': {
            'slave_id': 1,
            'holding_registers': {0: 2500, 1: 10130},
            'coil_registers': {0: False},
            'max_register_read': 10,
            'max_coil_read': 10,
            'max_register_write': 0,
            'max_coil_write': 0,
        },
        'monitoring': {
            'metrics_enabled': True,
            'metrics_port': 9090,
            'metrics_path': '/metrics',
            'health_check_enabled': True,
        },
        'logging': {
            'level': 'INFO',
            'format': 'json',
            'audit_enabled': True,
        },
        'backend': {
            'type': 'simulator',
        },
    }


@pytest.fixture
def config_file(tmp_path, sample_config):
    """Create temporary config file"""
    config_path = tmp_path / "config.yaml"
    with open(config_path, 'w') as f:
        yaml.dump(sample_config, f)
    return str(config_path)


class TestGatewayConfig:
    """Test configuration loading and validation"""

    def test_load_valid_config(self, config_file):
        """Test loading a valid configuration"""
        gateway = ProtocolGateway(config_path=config_file)
        assert gateway.config is not None
        assert gateway.config.server['opcua_port'] == 4840
        assert gateway.config.server['modbus_port'] == 502

    def test_config_validation(self, sample_config):
        """Test pydantic validation"""
        config = GatewayConfig(**sample_config)
        assert config.server['read_only'] is True
        assert len(config.security['allowed_ips']) == 2

    def test_missing_config_file(self, tmp_path):
        """Test behavior with missing config file"""
        with pytest.raises(SystemExit):
            ProtocolGateway(config_path=str(tmp_path / "nonexistent.yaml"))


class TestIPFiltering:
    """Test IP address filtering"""

    def test_allowed_ip_internal_network(self, config_file):
        """Test that internal IPs are allowed"""
        gateway = ProtocolGateway(config_path=config_file)

        # Test IPs from allowed networks
        assert gateway._is_ip_allowed("10.0.0.1") is True
        assert gateway._is_ip_allowed("10.255.255.255") is True
        assert gateway._is_ip_allowed("192.168.1.100") is True

    def test_blocked_ip_external(self, config_file):
        """Test that external IPs are blocked"""
        gateway = ProtocolGateway(config_path=config_file)

        # Test IPs from disallowed networks
        assert gateway._is_ip_allowed("1.1.1.1") is False
        assert gateway._is_ip_allowed("8.8.8.8") is False
        assert gateway._is_ip_allowed("172.16.0.1") is False

    def test_invalid_ip_address(self, config_file):
        """Test handling of invalid IP addresses"""
        gateway = ProtocolGateway(config_path=config_file)
        assert gateway._is_ip_allowed("invalid-ip") is False


class TestOPCUAServer:
    """Test OPC-UA server functionality"""

    @pytest.mark.asyncio
    async def test_opcua_server_initialization(self, config_file):
        """Test OPC-UA server setup"""
        gateway = ProtocolGateway(config_path=config_file)

        # Mock the OPC-UA server to avoid actual network binding
        with patch('gateway.OPCUAServer') as mock_server:
            mock_instance = MagicMock()
            mock_instance.init = AsyncMock()
            mock_instance.register_namespace = AsyncMock(return_value=2)
            mock_instance.get_objects_node = MagicMock()

            mock_objects = MagicMock()
            mock_objects.add_object = AsyncMock()
            mock_instance.get_objects_node.return_value = mock_objects

            mock_gateway_obj = MagicMock()
            mock_gateway_obj.add_variable = AsyncMock()
            mock_objects.add_object.return_value = mock_gateway_obj

            mock_instance.start = AsyncMock()
            mock_server.return_value = mock_instance

            await gateway.setup_opcua_server()

            # Verify server was configured
            mock_instance.init.assert_called_once()
            mock_instance.start.assert_called_once()

            # Verify nodes were created
            assert mock_gateway_obj.add_variable.call_count == len(gateway.config.opcua['nodes'])


class TestModbusServer:
    """Test Modbus TCP server functionality"""

    def test_modbus_server_initialization(self, config_file):
        """Test Modbus server setup"""
        gateway = ProtocolGateway(config_path=config_file)

        identity = gateway.setup_modbus_server()

        # Verify context was created
        assert gateway.modbus_context is not None

        # Verify device identification
        assert identity.VendorName == 'Energy K8s Platform'
        assert identity.ProductCode == 'OT-GW-001'


class TestSecurityFeatures:
    """Test security features"""

    def test_read_only_mode_enabled(self, config_file):
        """Test that read-only mode is enforced"""
        gateway = ProtocolGateway(config_path=config_file)
        assert gateway.config.server['read_only'] is True

    def test_rate_limiting_configured(self, config_file):
        """Test rate limiting configuration"""
        gateway = ProtocolGateway(config_path=config_file)
        rate_limit = gateway.config.security['rate_limit']

        assert rate_limit['requests_per_minute'] == 100
        assert rate_limit['burst'] == 20

    def test_session_limits(self, config_file):
        """Test session limit configuration"""
        gateway = ProtocolGateway(config_path=config_file)
        assert gateway.config.security['max_concurrent_sessions'] == 50
        assert gateway.config.security['session_timeout_seconds'] == 300


class TestHealthChecks:
    """Test health check endpoints"""

    @pytest.mark.asyncio
    async def test_health_endpoint_running(self, config_file):
        """Test health check when gateway is running"""
        from gateway import health_check, gateway_instance

        # Mock gateway instance
        global gateway_instance
        gateway_instance = Mock()
        gateway_instance.running = True
        gateway_instance.startup_time = asyncio.get_event_loop().time()

        response = await health_check()
        assert response['status'] == 'healthy'
        assert 'uptime_seconds' in response

    @pytest.mark.asyncio
    async def test_liveness_probe(self):
        """Test liveness probe"""
        from gateway import liveness

        response = await liveness()
        assert response['status'] == 'alive'


class AsyncMock(Mock):
    """Helper class for async mocking"""
    async def __call__(self, *args, **kwargs):
        return super(AsyncMock, self).__call__(*args, **kwargs)


# Integration tests would go here
# These would require actual OPC-UA and Modbus clients


if __name__ == '__main__':
    pytest.main([__file__, '-v', '--tb=short'])
