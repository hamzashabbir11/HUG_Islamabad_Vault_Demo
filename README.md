# vault-demo: no secret zero

A Lambda logs in to Vault with its own IAM role (Vault AWS auth, IAM type). No token, password or secret is stored in the Lambda or its environment.

```
.
├── template.yaml           SAM: 2 SGs, 2 IAM roles, Vault EC2, Lambda (in your default VPC)
├── samconfig.toml          stack name vault-demo
├── lambda/app.py           login → write → read → forbidden read (the only file in the function)
├── layer/requirements.txt  hvac, built into the Lambda layer vault-demo-deps
└── scripts/vault-setup.sh  paste on the EC2 via SSM: install, init/unseal, KV, policy, AWS auth
```

- **Vault EC2**: Amazon Linux 2023, t3.micro, no key pair, admin access over SSM only. Its role has `iam:GetRole` on the Lambda role only.
- **Vault SG**: inbound 8200 from the Lambda's SG only. No port 22.
- **Lambda `vault-demo`**: Python 3.12 + hvac, IAM role `vault-demo-lambda`. Its env vars are just `VAULT_ADDR` and `VAULT_ROLE`.
- Vault listens on plain HTTP inside the VPC (no TLS) to keep the demo simple. Don't run it like this outside a demo.

## Deploy (laptop)

```bash
git clone https://github.com/hamzashabbir11/HUG_Islamabad_Vault_Demo.git
cd HUG_Islamabad_Vault_Demo
export AWS_PROFILE=<profile> AWS_REGION=<region>

VPC=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
SUBNET=$(aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC Name=default-for-az,Values=true --query 'Subnets[0].SubnetId' --output text)

sam build
sam deploy --parameter-overrides VpcId=$VPC SubnetId=$SUBNET
```

## Set up Vault (live)

```bash
aws ssm start-session --target <VaultInstanceId from the outputs>
sudo -i
```

Paste the 5 steps of `scripts/vault-setup.sh`: install → configure and start → init and unseal → KV and policy → AWS auth.

## Run the demo

```bash
aws lambda invoke --function-name vault-demo out.json >/dev/null && jq . out.json
```

```json
{
  "policies": ["default", "demo-rw"],
  "read_back": { "message": "Hello HUG Islamabad" },
  "secret/prod/database": "permission denied"
}
```

To show that no secrets are stored: `aws lambda get-function-configuration --function-name vault-demo --query Environment`

## Tear down

```bash
sam delete --stack-name vault-demo
```

The Lambda's network interface can take 10–20 minutes to release, so the SG delete may wait. That's normal.
