#!/bin/bash
set -euo pipefail

# Tests extensions.<name>.imageOverrides, applied on top of the picked imageVectorOverwrite list.
# Usage: ./ci/test-image-overrides.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHART_DIR="$(dirname "$SCRIPT_DIR")"
ERR="$(mktemp)"
LIST="$(mktemp)"
trap 'rm -f "$ERR" "$LIST"' EXIT
FAILED=0

render() {
  helm template test "$CHART_DIR" \
    -f "$CHART_DIR/values.yaml" \
    -f "$CHART_DIR/ci/test-values.yaml" \
    -f "$CHART_DIR/ci/test-image-overrides-values.testvalues" \
    --show-only templates/extension-calico.yaml "$@"
}

# Prints the calico image list as "name repository tag targetVersion" lines ("-": no targetVersion).
images() {
  yq '.spec.deployment.extension.values.imageVectorOverwrite' |
    yq '.images[] | [.name, .repository, .tag, (.targetVersion // "-")] | join(" ")'
}

expect_images() { # label, expected lines, extra helm args...
  local label=$1 expected=$2 out actual
  shift 2
  if ! out=$(render "$@" 2>"$ERR"); then
    echo "[FAIL] $label: rendering failed"
    cat "$ERR"
    FAILED=$((FAILED + 1))
    return
  fi
  actual=$(echo "$out" | images)
  if [ "$actual" = "$expected" ]; then
    echo "[PASS] $label"
  else
    echo "[FAIL] $label"
    echo "  expected:"
    echo "$expected" | sed 's/^/    /'
    echo "  got:"
    echo "$actual" | sed 's/^/    /'
    FAILED=$((FAILED + 1))
  fi
}

expect_error() { # label, expected error text, extra helm args...
  local label=$1 message=$2
  shift 2
  if render "$@" >/dev/null 2>"$ERR"; then
    echo "[FAIL] $label: rendering succeeded"
    FAILED=$((FAILED + 1))
  elif grep -qF "$message" "$ERR"; then
    echo "[PASS] $label"
  else
    echo "[FAIL] $label: expected an error containing \"$message\""
    cat "$ERR"
    FAILED=$((FAILED + 1))
  fi
}

echo "Testing imageOverrides..."
echo "==========================================="

expect_images "an override replaces its entry in place, same-name entries collapse into one at the first position, other entries stay, missing images are appended" \
"bird-exporter example.org/pinned/bird_exporter sha256:2222222222222222222222222222222222222222222222222222222222222222 -
calico-node example.org/pinned/calico/node v3.30.9 -
calico-cni example.org/garden/calico/cni v3.30.0 -
multus-cni example.org/pinned/multus-cni v4.2.4 -"

expect_images "without imageOverrides the list is unchanged" \
"bird-exporter example.org/garden/bird_exporter sha256:1111111111111111111111111111111111111111111111111111111111111111 -
calico-node example.org/garden/calico/node v3.30.0 < 1.34
calico-cni example.org/garden/calico/cni v3.30.0 -
calico-node example.org/garden/calico/node v3.31.0 >= 1.34" \
  --set-json 'extensions.calico.imageOverrides=null'

cat > "$LIST" <<'EOF'
images:
- name: bird-exporter
  repository: example.org/garden/bird_exporter
  tag: sha256:1111111111111111111111111111111111111111111111111111111111111111
- name: calico-cni
  repository: example.org/garden/calico/cni
  tag: v3.30.0
EOF
expect_images "a list given as a YAML string works too (appended images in name order)" \
"bird-exporter example.org/pinned/bird_exporter sha256:2222222222222222222222222222222222222222222222222222222222222222 -
calico-cni example.org/garden/calico/cni v3.30.0 -
calico-node example.org/pinned/calico/node v3.30.9 -
multus-cni example.org/pinned/multus-cni v4.2.4 -" \
  --set-file "extensions.calico.imageVectorOverwrite=$LIST"

expect_error "imageOverrides as a list fails" \
  "imageOverrides must be a map" \
  --set-json 'extensions.calico.imageOverrides=["bird-exporter"]'

expect_error "an override that is not a map fails" \
  "imageOverrides.bird-exporter must be a map" \
  --set-json 'extensions.calico.imageOverrides={"bird-exporter":"v1.4.5"}'

echo "==========================================="
if [ "$FAILED" -ne 0 ]; then
  echo "$FAILED test(s) failed"
  exit 1
fi
echo "All tests passed!"
