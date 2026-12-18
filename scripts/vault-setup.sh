#!/usr/bin/env bash
# vault-setup.sh - paste step by step on the vault-demo EC2:
#   aws ssm start-session --target <VaultInstanceId>
#   sudo -i

# STEP 1 - Install Vault (package brings the vault user and systemd unit)
curl -fsSL https://rpm.releases.hashicorp.com/AmazonLinux/hashicorp.repo -o /etc/yum.repos.d/hashicorp.repo
dnf install -y -q vault jq

# STEP 2 - Configure and start: single node, Raft storage, HTTP on :8200 (no TLS, demo only)
cat > /etc/vault.d/vault.hcl <<'EOF'
storage "raft" {
  path    = "/opt/vault/data"
  node_id = "vault-demo-1"
}

listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = true
}

api_addr      = "http://127.0.0.1:8200"
cluster_addr  = "https://127.0.0.1:8201"
disable_mlock = true
EOF
systemctl enable --now vault
export VAULT_ADDR=http://127.0.0.1:8200
sleep 3

# STEP 3 - Initialise and unseal: 5 key shares, any 3 unseal
#   Prints all 5 unseal keys + root token on screen AND saves them to /root/vault-init.json
#   (demo only: in real life the 5 keys go to 5 different people)
umask 077
vault operator init -key-shares=5 -key-threshold=3 -format=json | tee /root/vault-init.json | jq
vault operator unseal "$(jq -r '.unseal_keys_b64[0]' /root/vault-init.json)"   # Unseal Progress 1/3
vault operator unseal "$(jq -r '.unseal_keys_b64[1]' /root/vault-init.json)"   # Unseal Progress 2/3
vault operator unseal "$(jq -r '.unseal_keys_b64[2]' /root/vault-init.json)"   # Sealed false
export VAULT_TOKEN="$(jq -r '.root_token' /root/vault-init.json)"
sleep 3
vault status

# STEP 4 - KV v2 at secret/, policy demo-rw, and a secret the Lambda must NOT read
vault secrets enable -path=secret kv-v2

vault policy write demo-rw - <<'EOF'
path "secret/data/demo/*" {
  capabilities = ["create", "read", "update"]
}
EOF

vault kv put secret/prod/database password=not-for-lambda

# STEP 5 - AWS auth (IAM type), bound to the Lambda's IAM role
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

vault auth enable aws
vault write auth/aws/role/demo-lambda \
  auth_type=iam \
  bound_iam_principal_arn="arn:aws:iam::${ACCOUNT_ID}:role/vault-demo-lambda" \
  token_policies=demo-rw \
  token_ttl=5m

# After the Lambda runs:
# vault kv get secret/demo/hug-islamabad
