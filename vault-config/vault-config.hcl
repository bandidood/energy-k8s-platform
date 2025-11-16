storage "raft" {
  path = "/vault/data"
  node_id = "vault-node-1"
  
  retry_join {
    leader_api_addr = "https://vault-0.vault-internal:8200"
  }
  retry_join {
    leader_api_addr = "https://vault-1.vault-internal:8200"
  }
  retry_join {
    leader_api_addr = "https://vault-2.vault-internal:8200"
  }
}

listener "tcp" {
  address = "0.0.0.0:8200"
  cluster_address = "0.0.0.0:8201"
  tls_cert_file = "/vault/tls/tls.crt"
  tls_key_file = "/vault/tls/tls.key"
  tls_client_ca_file = "/vault/tls/ca.crt"
  tls_require_and_verify_client_cert = true
  tls_min_version = "tls13"
}

# HSM integration for master key
seal "pkcs11" {
  lib = "/usr/lib/libCryptoki2_64.so"
  slot = "0"
  pin = "env:VAULT_HSM_PIN"
  key_label = "vault-master-key"
  hmac_key_label = "vault-hmac-key"
  generate_key = true
}

# Alternative: Auto-unseal with cloud KMS for non-HSM environments
# seal "awskms" {
#   region = "us-east-1"
#   kms_key_id = "alias/vault-unseal-key"
# }

api_addr = "https://vault.ot.cluster.local:8200"
cluster_addr = "https://vault-internal.ot.cluster.local:8201"
ui = false
disable_mlock = false

telemetry {
  prometheus_retention_time = "30s"
  disable_hostname = false
  unauthenticated_metrics_access = false
}

# Audit logging to SIEM
audit {
  file {
    path = "/vault/audit/audit.log"
    mode = "0600"
    format = "json"
    prefix = "vault-ot"
  }
  
  syslog {
    address = "siem.management.svc:514"
    tag = "vault"
    facility = "LOCAL7"
  }
}

# High availability
ha_storage "consul" {
  address = "consul.management.svc:8500"
  path = "vault/"
  scheme = "https"
  tls_cert_file = "/vault/consul-tls/tls.crt"
  tls_key_file = "/vault/consul-tls/tls.key"
  tls_ca_file = "/vault/consul-tls/ca.crt"
}
