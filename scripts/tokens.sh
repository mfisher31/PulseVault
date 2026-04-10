#!/bin/bash
# Exercises the Admin API Token endpoints against the running backend.
# Reads INTERNAL_ADMIN_SECRET from pulsevault/.env automatically.
#
# Usage:
#   ./scripts/checktokens.sh                        # list all tokens
#   ./scripts/checktokens.sh users                  # list users that have tokens
#   ./scripts/checktokens.sh create <userId> <name> # create a token for a user
#   ./scripts/checktokens.sh revoke <tokenId>        # revoke a token by id

set -e

BACKEND_URL="${BACKEND_URL:-http://localhost:3000}"
ENV_FILE="$(dirname "$0")/../pulsevault/.env"

# Load INTERNAL_ADMIN_SECRET from pulsevault/.env if not already set
if [ -z "$INTERNAL_ADMIN_SECRET" ] && [ -f "$ENV_FILE" ]; then
  INTERNAL_ADMIN_SECRET=$(grep '^INTERNAL_ADMIN_SECRET=' "$ENV_FILE" | cut -d= -f2-)
fi

if [ -z "$INTERNAL_ADMIN_SECRET" ]; then
  echo "Error: INTERNAL_ADMIN_SECRET not found in pulsevault/.env and not set in environment."
  exit 1
fi

CMD="${1:-list}"

case "$CMD" in
  list)
    echo "==> GET /admin/api-tokens"
    curl -s -X GET "$BACKEND_URL/admin/api-tokens" \
      -H "x-internal-admin-secret: $INTERNAL_ADMIN_SECRET" \
      | jq .
    ;;

  users)
    echo "==> GET /admin/api-tokens/users"
    curl -s -X GET "$BACKEND_URL/admin/api-tokens/users" \
      -H "x-internal-admin-secret: $INTERNAL_ADMIN_SECRET" \
      | jq .
    ;;

  create)
    USER_ID="${2:?Usage: $0 create <userId> <tokenName> [permission1,permission2,...]}"
    TOKEN_NAME="${3:?Usage: $0 create <userId> <tokenName> [permission1,permission2,...]}"
    PERMS_RAW="${4:-read}"
    # Convert comma-separated permissions to JSON array
    PERMISSIONS=$(echo "$PERMS_RAW" | tr ',' '\n' | jq -R . | jq -sc .)
    BODY=$(jq -n \
      --arg userId "$USER_ID" \
      --arg name "$TOKEN_NAME" \
      --argjson permissions "$PERMISSIONS" \
      '{userId: $userId, name: $name, permissions: $permissions}')
    echo "==> POST /admin/api-tokens"
    echo "    Body: $BODY"
    curl -s -X POST "$BACKEND_URL/admin/api-tokens" \
      -H "x-internal-admin-secret: $INTERNAL_ADMIN_SECRET" \
      -H "content-type: application/json" \
      -d "$BODY" \
      | jq .
    ;;

  revoke)
    TOKEN_ID="${2:?Usage: $0 revoke <tokenId>}"
    echo "==> POST /admin/api-tokens/$TOKEN_ID/revoke"
    curl -s -X POST "$BACKEND_URL/admin/api-tokens/$TOKEN_ID/revoke" \
      -H "x-internal-admin-secret: $INTERNAL_ADMIN_SECRET" \
      | jq .
    ;;

  *)
    echo "Unknown command: $CMD"
    echo "Usage: $0 [list|users|create|revoke]"
    exit 1
    ;;
esac
