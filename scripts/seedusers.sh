#!/bin/bash
# Inserts a handful of dummy regular users into the local dev database.
# Usage: ./scripts/seedusers.sh

set -e

docker compose exec -T postgres \
  psql -U pulsevault -d pulsevault << 'SQL'

INSERT INTO "user" (id, name, email, "emailVerified", "createdAt", "updatedAt")
VALUES
  ('seed_user_001', 'Alice Martin',   'alice@example.com',   true,  NOW(), NOW()),
  ('seed_user_002', 'Bob Nguyen',     'bob@example.com',     true,  NOW(), NOW()),
  ('seed_user_003', 'Carol Smith',    'carol@example.com',   false, NOW(), NOW()),
  ('seed_user_004', 'David Lee',      'david@example.com',   true,  NOW(), NOW()),
  ('seed_user_005', 'Eva Rosenberg',  'eva@example.com',     false, NOW(), NOW())
ON CONFLICT (email) DO NOTHING
RETURNING id, name, email, role;

SQL
