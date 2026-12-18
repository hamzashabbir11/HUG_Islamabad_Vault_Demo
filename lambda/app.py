"""vault-demo Lambda: log in to Vault with this function's IAM role, then
write a secret, read it back, and try a path the policy does not allow.

Nothing secret is stored here or in the environment. The only "credential" is
the short-lived AWS session the Lambda service already gives this function.
"""

import os

import boto3
import hvac
from hvac.exceptions import Forbidden

VAULT_ADDR = os.environ["VAULT_ADDR"]
VAULT_ROLE = os.environ.get("VAULT_ROLE", "demo-lambda")


def handler(event, context):
    # 1. Log in. hvac signs an sts:GetCallerIdentity request with this function's
    #    role credentials and sends the signed request (not the keys) to Vault.
    #    Vault asks STS who signed it, then returns a token with policy demo-rw.
    creds = boto3.Session().get_credentials().get_frozen_credentials()
    client = hvac.Client(url=VAULT_ADDR, timeout=5)
    login = client.auth.aws.iam_login(
        creds.access_key, creds.secret_key, creds.token, role=VAULT_ROLE
    )
    print("1. logged in, policies:", login["auth"]["token_policies"])

    kv = client.secrets.kv.v2

    # 2. Write a secret under secret/demo/...
    kv.create_or_update_secret(
        path="demo/hug-islamabad",
        secret={"message": "Hello HUG Islamabad"},
        mount_point="secret",
    )
    print("2. wrote secret/demo/hug-islamabad")

    # 3. Read it back.
    data = kv.read_secret_version(
        path="demo/hug-islamabad", mount_point="secret", raise_on_deleted_version=True
    )["data"]["data"]
    print("3. read it back:", data)

    # 4. Try a path outside the policy. Expected: permission denied.
    try:
        kv.read_secret_version(
            path="prod/database", mount_point="secret", raise_on_deleted_version=True
        )
        denied = "UNEXPECTED: read succeeded"
    except Forbidden:
        denied = "permission denied"
    print("4. secret/prod/database:", denied)

    return {
        "policies": login["auth"]["token_policies"],
        "read_back": data,
        "secret/prod/database": denied,
    }
