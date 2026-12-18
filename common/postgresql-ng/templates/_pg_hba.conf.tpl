{{- include "postgresql-ng.tls.validate" . -}}

{{ .Files.Get "docker/pg_hba.conf" }}

{{- if not (or .Values.tls.enabled .Values.global.postgresTLS.enabled) }}
host    all             all             all                   scram-sha-256
{{- else }}

  {{- /* Allowlist (scram-sha-256) must precede the catch-all rules below. */}}
  {{- range $rule := .Values.tls.hba.rules }}
hostssl {{ $rule.database }} {{ $rule.user }} {{ $rule.source }} scram-sha-256
  {{- end }}

  {{- /* The 127.0.0.1 pg_isready probes use the loopback trust rule in the base file. */}}
hostnossl all           all             all                   reject
host    all             all             all                   reject
{{- end }}