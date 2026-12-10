#!/bin/sh
set -e

# Render per-filer harvest config from the shared template, substituting only the
# 4 filer-identity env vars injected by netappsd.  Specifying variables explicitly
# prevents accidentally expanding $ characters that appear in collector YAML references.
HARVEST_TPL=/etc/harvest/harvest.yaml
HARVEST_YML=/opt/harvest/harvest.yml

if command -v envsubst > /dev/null 2>&1; then
    envsubst '${FILER_NAME} ${FILER_ADDR} ${FILER_AZ} ${FILER_HOST}' < "$HARVEST_TPL" > "$HARVEST_YML"
else
    # Fallback: sed replacement when envsubst is not available in the harvest image.
    sed \
        -e "s@\${FILER_NAME}@${FILER_NAME}@g" \
        -e "s@\${FILER_ADDR}@${FILER_ADDR}@g" \
        -e "s@\${FILER_AZ}@${FILER_AZ}@g" \
        -e "s@\${FILER_HOST}@${FILER_HOST}@g" \
        "$HARVEST_TPL" > "$HARVEST_YML"
fi

echo "Config rendered for filer: $FILER_NAME (addr: $FILER_ADDR, az: $FILER_AZ)"
exec /opt/harvest/bin/harvest start -f --debug=false
