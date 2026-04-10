#!/bin/bash
# Integration tests for the Admin API Token endpoints.
# Requires the full stack to be running (docker compose up -d).
#
# Usage: ./scripts/checktokens.sh

SCRIPT_DIR="$(dirname "$0")"
TOKENS="$SCRIPT_DIR/tokens.sh"
PASS=0
FAIL=0

# Load secret the same way tokens.sh does
BACKEND_URL="${BACKEND_URL:-http://localhost:3000}"
ENV_FILE="$SCRIPT_DIR/../pulsevault/.env"
if [ -z "$INTERNAL_ADMIN_SECRET" ] && [ -f "$ENV_FILE" ]; then
  INTERNAL_ADMIN_SECRET=$(grep '^INTERNAL_ADMIN_SECRET=' "$ENV_FILE" | cut -d= -f2-)
fi

ok()   { echo "  ✅  $1"; PASS=$((PASS+1)); }
fail() { echo "  ❌  $1"; FAIL=$((FAIL+1)); echo "     output: $2"; }

# ── seed test user ─────────────────────────────────────────────────────────────
TEST_USER_ID="test_token_user_001"
TEST_EMAIL="tokentest@example.com"
docker compose exec -T postgres \
  psql -U pulsevault -d pulsevault -q \
  -c "INSERT INTO \"user\" (id, name, email, \"emailVerified\", \"createdAt\", \"updatedAt\")
      VALUES ('$TEST_USER_ID', 'Token Test User', '$TEST_EMAIL', true, NOW(), NOW())
      ON CONFLICT (email) DO NOTHING;" > /dev/null

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  PulseVault API Token — integration tests"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# ── 1. list tokens ─────────────────────────────────────────────────────────────
echo "[ 1 ] List all tokens"
OUT=$("$TOKENS" list 2>&1)
echo "$OUT" | grep -q '"tokens"' \
  && ok "GET /admin/api-tokens returns tokens object" \
  || fail "GET /admin/api-tokens unexpected response" "$OUT"

# ── 2. list users ──────────────────────────────────────────────────────────────
echo ""
echo "[ 2 ] List users"
OUT=$("$TOKENS" users 2>&1)
echo "$OUT" | grep -qE '"users"|"email"|\[\]' \
  && ok "GET /admin/api-tokens/users returns user list" \
  || fail "GET /admin/api-tokens/users unexpected response" "$OUT"

# ── 3. create a token (direct curl so we get clean JSON to parse) ──────────────
echo ""
echo "[ 3 ] Create token"
BODY=$(jq -n \
  --arg userId "$TEST_USER_ID" \
  --arg name "ci-test-token" \
  --argjson permissions '["issue_view","upload"]' \
  '{userId: $userId, name: $name, permissions: $permissions}')
CREATE_OUT=$(curl -s -X POST "$BACKEND_URL/admin/api-tokens" \
  -H "x-internal-admin-secret: $INTERNAL_ADMIN_SECRET" \
  -H "content-type: application/json" \
  -d "$BODY")
echo "$CREATE_OUT" | jq .record 2>/dev/null || echo "$CREATE_OUT"
echo "$CREATE_OUT" | grep -q '"token"' \
  && ok "POST /admin/api-tokens returns token" \
  || fail "POST /admin/api-tokens unexpected response" "$CREATE_OUT"
TOKEN_ID=$(echo "$CREATE_OUT" | jq -r '.record.id // empty' 2>/dev/null || true)

# ── 4. token appears in list ───────────────────────────────────────────────────
echo ""
echo "[ 4 ] Token appears in list"
if [ -n "$TOKEN_ID" ]; then
  OUT=$("$TOKENS" list 2>&1)
  echo "$OUT" | grep -q "$TOKEN_ID" \
    && ok "created token id found in GET /admin/api-tokens" \
    || fail "created token id missing from list" "$OUT"
else
  fail "skipped — could not extract token id from create response" "$CREATE_OUT"
fi

# ── 5. wrong secret is rejected ───────────────────────────────────────────────
echo ""
echo "[ 5 ] Auth rejected with wrong secret"
OUT=$(INTERNAL_ADMIN_SECRET="wrong-secret" "$TOKENS" list 2>&1 || true)
echo "$OUT" | grep -qEi 'unauthorized|401|statusCode' \
  && ok "wrong secret returns Unauthorized" \
  || fail "expected Unauthorized, got something else" "$OUT"

# ── 6. revoke the token ────────────────────────────────────────────────────────
echo ""
echo "[ 6 ] Revoke token"
if [ -n "$TOKEN_ID" ]; then
  OUT=$("$TOKENS" revoke "$TOKEN_ID" 2>&1)
  echo "$OUT" | grep -qE '\{|\[|success|revoked|200' \
    && ok "POST /admin/api-tokens/:id/revoke returned a response" \
    || fail "revoke returned unexpected output" "$OUT"
else
  fail "skipped — no token id available" ""
fi

# ── 7. revoked token shows revokedAt in list ──────────────────────────────────
echo ""
echo "[ 7 ] Revoked token marked as revoked in list"
if [ -n "$TOKEN_ID" ]; then
  OUT=$(curl -s "$BACKEND_URL/admin/api-tokens" \
    -H "x-internal-admin-secret: $INTERNAL_ADMIN_SECRET")
  REVOKED_AT=$(echo "$OUT" | jq -r --arg id "$TOKEN_ID" \
    '.tokens[] | select(.id == $id) | .revokedAt // empty' 2>/dev/null || true)
  [ -n "$REVOKED_AT" ] \
    && ok "revoked token has revokedAt=$REVOKED_AT" \
    || fail "token revokedAt is null — revoke may not have worked" "$OUT"
else
  fail "skipped — no token id available" ""
fi

# ── 8. revoke unknown id returns error ────────────────────────────────────────
echo ""
echo "[ 8 ] Revoke non-existent token"
OUT=$("$TOKENS" revoke "nonexistent-id-000" 2>&1 || true)
echo "$OUT" | grep -qEi '"error"|404|not found|statusCode' \
  && ok "revoking unknown id returns an error" \
  || fail "expected an error for unknown token id" "$OUT"

# NOTE: Tests 9+ (using an issued token against a protected endpoint) cannot be
# added yet. The admin ApiToken system (pv_live_* tokens, verifyApiToken in
# api-token-utils.ts) has no HTTP endpoint that consumes those tokens yet.
# The /api/qr/deeplink route uses Better Auth's separate verifyApiKey system,
# which is a different feature entirely. Once a route is wired up to call
# verifyApiToken(), add tests here.

# ── summary ───────────────────────────────────────────────────────────────────
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Results: $PASS passed, $FAIL failed"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

[ "$FAIL" -eq 0 ]
