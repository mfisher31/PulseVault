#!/bin/bash
# Usage: ./scripts/setrole.sh <email> <role>
# Example: ./scripts/setrole.sh alice@example.com admin

set -e

EMAIL="${1:?Usage: $0 <email> <role>}"
ROLE="${2:?Usage: $0 <email> <role>}"

docker compose exec postgres \
  psql -U pulsevault -d pulsevault \
  -c "UPDATE \"user\" SET role = '$ROLE' WHERE email = '$EMAIL' RETURNING id, email, role;"
