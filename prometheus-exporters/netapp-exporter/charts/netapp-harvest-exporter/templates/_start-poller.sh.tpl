#!/bin/sh
set -e

HARVEST_TPL=/opt/harvest/harvest.yml.tpl
HARVEST_YML=/opt/harvest/harvest.yml
CREDS_DIR=/opt/harvest/creds
CREDS_FILE=/opt/harvest/credentials.yaml

# Render per-filer harvest config from the shared template.
sed \
    -e "s@\${FILER_NAME}@${FILER_NAME}@g" \
    -e "s@\${FILER_ADDR}@${FILER_ADDR}@g" \
    -e "s@\${FILER_AZ}@${FILER_AZ}@g" \
    -e "s@\${FILER_HOST}@${FILER_HOST}@g" \
    "$HARVEST_TPL" > "$HARVEST_YML"

# Assemble credentials.yaml from the rotator-managed Secret keys (username + password).
printf 'Pollers:\n  %s:\n    username: %s\n    password: %s\n' \
    "$FILER_NAME" \
    "$(cat "$CREDS_DIR/username")" \
    "$(cat "$CREDS_DIR/password")" \
    > "$CREDS_FILE"

echo "Config rendered for filer: $FILER_NAME (addr: $FILER_ADDR, az: $FILER_AZ)"
exec /opt/harvest/bin/harvest start -f --debug=false
