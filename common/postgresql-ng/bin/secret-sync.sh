#!/usr/bin/env bash
# Signals secret rotations to a running PostgreSQL without restarting it:
# TLS change -> pg_reload_conf(), password change -> ALTER ROLE.
set -euo pipefail

trap 'kill $! 2>/dev/null; exit 0' TERM INT

server_dir=/tls-server
pguser_dir=/pguser
poll_interval="${POLL_INTERVAL:-30}"

log() { printf 'secret-sync: %s\n' "$*" >&2; }

psql() {
  "$PGBIN/psql" --quiet --host /var/run/postgresql --username postgres \
    --dbname postgres --no-password --no-psqlrc --set ON_ERROR_STOP=1 "$@"
}

fingerprint() {
  local f
  for f in "$server_dir"/tls.crt "$server_dir"/tls.key "$pguser_dir"/*/password; do
    if [[ -f $f ]]; then cat "$f"; fi
  done | sha256sum | awk '{print $1}'
}

apply_passwords() {
  local file user rc=0
  for file in "$pguser_dir"/*/password; do
    [[ -f $file ]] || continue
    user=${file%/*}; user=${user##*/}
    echo "ALTER ROLE \"$user\" PASSWORD :'pw'" | psql --set "pw=$(cat "$file")" 2>&1 \
      || { log "password update failed for $user"; rc=1; }
  done
  return $rc
}

sweep() {
  local now
  now=$(fingerprint)
  if [[ $now != "$last" ]]; then
    # shellcheck disable=SC2069 # intentional: stderr stays on the log, the reload result table is dropped
    if psql --command 'SELECT pg_reload_conf()' 2>&1 >/dev/null && apply_passwords; then
      last=$now
      log "secrets changed: reloaded configuration, re-applied passwords"
    else
      log "update failed, will retry on next sweep"
    fi
  fi
}

wake() {
  local d paths=("$server_dir")
  for d in "$pguser_dir"/*/; do
    [[ -d $d ]] && paths+=("$d")
  done
  # Watch in the background and wait on it so the TERM trap can interrupt us.
  inotifywait -q -t "$poll_interval" -- "${paths[@]}" >/dev/null 2>&1 &
  # If the watcher exited early (rc != 0), top up the interval with a sleep.
  wait $! || {
    sleep "$poll_interval" &
    wait $!
  }
}

last=$(fingerprint)

if command -v inotifywait >/dev/null; then
  log "watching secret volumes (backstop sweep every ${poll_interval}s)"
else
  log "inotifywait not found, polling every ${poll_interval}s"
fi

while true; do
  if command -v inotifywait >/dev/null; then wake; else sleep "$poll_interval" & wait $!; fi
  sweep
done
