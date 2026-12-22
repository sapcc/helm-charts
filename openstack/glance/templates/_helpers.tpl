{{/* vim: set filetype=mustache: */}}
{{/*
Expand the name of the chart.
*/}}
{{- define "name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | replace "_" "-" | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "fullname" -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | replace "_" "-" | trimSuffix "-" -}}
{{- end -}}

{{- define "glance.job_name" }}
  {{- $name := index . 1 }}
  {{- $skipHash := false }}
  {{- if gt (len .) 2 }}
    {{- $skipHash = index . 2 }}
  {{- end }}
  {{- with index . 0 }}
    {{- $hash := "" }}
    {{- if not $skipHash }}
      {{- $job := printf "glance.%s_job" ($name | replace "-" "_") }}
      {{- $content := list (tuple . true | include $job) (include (print .Template.BasePath "/etc-configmap.yaml") .) (include (print .Template.BasePath "/secrets.yaml") .) (include "proxysql_secret" .) }}
      {{- $hash = $content | join "\n" | sha256sum }}
    {{- end }}
{{- .Release.Name }}-{{ $name }}-{{ substr 0 4 $hash }}-{{ .Values.imageVersion | required "Please set glance.imageVersion or similar"}}
  {{- end }}
{{- end }}

{{- define "glance.service_dependencies" }}
  {{- template "glance.db_service" . }},{{ template "glance.memcached_service" . }}
{{- end }}

{{- define "glance.db_service" }}
  {{- include "utils.db_host" . }}
{{- end }}

{{- define "glance.memcached_service" }}
  {{- .Release.Name }}-memcached
{{- end }}

{{- define "glance.reloader.secrets" -}}
{{- $ctx := .ctx -}}
{{- $names := list (printf "%s-secrets" $ctx.Release.Name) -}}
{{- if $ctx.Values.proxysql.mode -}}
{{- $names = append $names (printf "%s-proxysql-etc" $ctx.Release.Name) -}}
{{- end -}}
{{- $names | join "," -}}
{{- end }}
