#!/bin/sh
set -eu

export CABAL_DIR="$CI_PROJECT_DIR/.cabal"
export TEST_DATABASE_URL="postgres://citadel:citadel@postgres:5432/citadel_test"

cd server
ormolu --mode check $(find app src test test-e2e -name '*.hs')
cabal update
cabal build all
cabal test citadel-test
DATABASE_URL="$TEST_DATABASE_URL?sslmode=disable" dbmate --migrations-dir db/migrations --no-dump-schema --wait up
cabal test citadel-e2e
cabal run -v0 citadel -- openapi > ../client/openapi.yaml

cd ../client
npm ci
npm run api
npm run check
npm test
# A no-op with the image's browser; an MR bumping Playwright runs on the image of the last main.
npx playwright install chromium
npx playwright test
git diff --exit-code -- openapi.yaml src/lib/api/generated
