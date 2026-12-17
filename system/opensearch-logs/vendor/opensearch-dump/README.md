# opensearch-dump vendor

Long-lived pod with the OpenSearch PIT + search_after exporter. Dumps any
index/data stream to NDJSON.zst chunks on a PVC (default 10 TiB). Not a
scheduled job — the pod sleeps so you can `kubectl exec` in and run the dump
manually.

The exporter is generic: query, time range, and source index pattern are all
supplied at runtime. See `opensearch-dump --help` inside the pod.

## Image reuse

This vendor reuses the `opensearch-tools` image. No separate image is built.
The image provides the exporter at `/usr/local/bin/opensearch-dump`,
alongside `jq`, `yq`, `vault`, `mutavault` and `zstd`.

The Deployment references `{{ .Values.global.registry }}/opensearch-tools:
{{ .Values.global.opensearchTools.tag }}`, the same convention used by the
other jobs in this chart.

## Enable / disable

Everything is gated on `opensearch-dump.enabled`. False by default in the
parent chart. Enable per-landscape in the environment's values file:

```yaml
opensearch-dump:
  enabled: true
  endpoint: https://opensearch-client.example.com:9200
  auth:
    username: admin
    password: <from your secrets store>
  persistence:
    size: 10Ti
    storageClass: <RWO-class-with-10TiB-headroom>
```

Disable by flipping back to `enabled: false` — PVC + Secret + Deployment
all stop rendering.

## Running a dump

After deploy, the pod sleeps. Shell in and launch:

```bash
POD=$(kubectl -n <namespace> get pod -l component=opensearch-dump -o name)
kubectl -n <namespace> exec -it $POD -- bash

# Inside the pod:
df -h /data                # verify mount
echo "$ENDPOINT $OS_USER"  # verify env (OS_PASSWORD intentionally not echoed)

# Dry run — 2 indices, measure rate / impact on live ingestion
opensearch-dump \
  --endpoint "$ENDPOINT" --user "$OS_USER" \
  --source-pattern '.ds-mylogs-*' \
  --out-dir "$OUT_DIR-test" \
  --workers 2 --limit 2 \
  --chunk-bytes 500000000

# Real run (example: narrow by service + container over a 15d window),
# in background, survives shell exit
nohup opensearch-dump \
  --endpoint "$ENDPOINT" --user "$OS_USER" \
  --source-pattern '.ds-mylogs-*' \
  --filter '{"term":{"resource.service.name":"my-service"}}' \
  --filter '{"term":{"resource.container.name":"my-container"}}' \
  --time-field '@timestamp' \
  --time-gte '2026-11-26T00:00:00Z' \
  --time-lte '2026-12-11T00:00:00Z' \
  --out-dir "$OUT_DIR" \
  --workers "$DEFAULT_WORKERS" \
  --chunk-bytes "$DEFAULT_CHUNK_BYTES" \
  --page-size "$DEFAULT_PAGE_SIZE" \
  --zstd-level "$DEFAULT_ZSTD_LEVEL" \
  > "$OUT_DIR/run.log" 2>&1 &
echo $! > "$OUT_DIR/run.pid"
```

## Monitor

```bash
kubectl -n <namespace> exec $POD -- tail -f /data/opensearch-dump/progress.log
kubectl -n <namespace> exec $POD -- du -sh /data/opensearch-dump
kubectl -n <namespace> exec $POD -- ls /data/opensearch-dump | wc -l
```

## On restart

If the container restarts (pod reschedule, OOM, etc.) the `nohup`'d dump
dies with it. Re-exec, re-launch with the same args — the script skips
chunk files that decode cleanly to end, overwrites interrupted ones.

## Stop without losing data

```bash
# Scale compute to 0, keep PVC + data
kubectl -n <namespace> scale deploy/opensearch-dump --replicas=0
```

Flipping `enabled: false` in the values file and applying deletes the
Deployment too — but the PVC is retained whether the chart deletes its
manifest or not (Helm doesn't own PVCs across upgrades by default; verify
your cluster's PV reclaim policy before trusting this).

## What it does NOT do

- No CronJob / scheduled execution — intentional, the pod is a persistent
  workbench
- No restore script
- No metrics endpoint — monitor via the progress.log and `du`
- No ServiceMonitor — nothing to scrape
