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

{{- define "barbican.external_ip" -}}
{{- $svc := .Values.services | default dict -}}
{{- .Values.global.barbican_external_ip | default $svc.externalip -}}
{{- end -}}

{{- define "barbican.db_service" }}
  {{- include "utils.db_host" . }}
{{- end }}

{{- define "barbican.service_dependencies" }}
  {{- template "barbican.db_service" . }}
{{- end }}

{{- define "job_name" }}
  {{- $name := index . 1 }}
  {{- with index . 0 }}
    {{- $all := list
          (include (print .Template.BasePath "/etc-configmap.yaml") .)
          (include (print .Template.BasePath "/secrets.yaml") .)
          (include "utils.proxysql.job_pod_settings" .)
          (include "utils.proxysql.volume_mount" .)
          (include "utils.proxysql.container" .)
          (include "utils.proxysql.volumes" .)
          (tuple . (dict) | include "utils.snippets.kubernetes_entrypoint_init_container")
      | join "\n" }}
    {{- $hash := $all | sha256sum }}
{{- .Release.Name }}-{{ $name }}-{{ substr 0 4 $hash }}-{{ .Values.imageVersionBarbicanApi | required "Please set barbican.imageVersionBarbicanApi" }}
  {{- end }}
{{- end }}

{{- define "barbican.tls.serving" -}}
{{- if or (eq .Values.tls.state "transition") (eq .Values.tls.state "enabled") -}}true{{- end -}}
{{- end -}}

{{/*
True when the shared /mnt/secrets tmpfs (the tls-secrets emptyDir) must exist:
either TLS is serving (tls-init writes the TLS key there) or the HSM config key
flow is enabled (hsm-config-key-init writes the key there). Both features share
the one volume + its fsGroup 65532.
*/}}
{{- define "barbican.secretsVolume.needed" -}}
{{- if or (include "barbican.tls.serving" .) .Values.hsmConfigKey.enabled -}}true{{- end -}}
{{- end -}}

{{- define "barbican.tls.ingressActive" -}}
{{- if or (eq .Values.tls.state "disabled") (eq .Values.tls.state "transition") -}}true{{- end -}}
{{- end -}}

{{- define "barbican.tls.validate" -}}
{{- if not (has .Values.tls.state (list "disabled" "transition" "enabled")) }}
  {{- fail "tls.state must be one of: disabled, transition, enabled" }}
{{- end }}
{{- if include "barbican.tls.serving" . }}
  {{- if not .Values.tls.keyGeneration }}
    {{- fail "tls.keyGeneration is required when TLS is serving (options: go-crypto, hsm-entropy, hsm-full, tpm-entropy)" }}
  {{- end }}
  {{- if not .Values.tls.keyWrapping }}
    {{- fail "tls.keyWrapping is required when TLS is serving (options: none, vault-transit, hsm, tpm)" }}
  {{- end }}
  {{- if not .Values.tls.keyStorage }}
    {{- fail "tls.keyStorage is required when TLS is serving (options: internal-k8s-secret, k8s-secret, vault-secret)" }}
  {{- end }}
  {{- if and (eq .Values.tls.keyWrapping "none") (eq .Values.tls.keyStorage "k8s-secret") (not .Values.tls.allowInsecureStorage) }}
    {{- fail "tls: unwrapped keys cannot be stored as plain-text K8s Secrets. Set tls.keyWrapping or tls.keyStorage, or set tls.allowInsecureStorage: true to acknowledge." }}
  {{- end }}
  {{- $svc := .Values.services | default dict }}
  {{- if not (.Values.global.barbican_external_ip | default $svc.externalip) }}
    {{- fail "TLS serving requires an external IP (global.barbican_external_ip or services.externalip): the public TLS Service only renders once the external IP is set." }}
  {{- end }}
{{- end }}
{{- $dep := lookup "apps/v1" "Deployment" .Release.Namespace "barbican-api" }}
{{- if $dep }}
  {{- $current := index (default dict $dep.metadata.annotations) "cloud.sap/tls-state" }}
  {{- if has $current (list "disabled" "transition" "enabled") }}
    {{- if or (and (eq $current "disabled") (eq .Values.tls.state "enabled")) (and (eq $current "enabled") (eq .Values.tls.state "disabled")) }}
      {{- fail (printf "tls.state cannot change directly from %s to %s; move through transition first." $current .Values.tls.state) }}
    {{- end }}
  {{- end }}
{{- end }}
{{- if eq .Values.tls.state "disabled" }}
  {{- $recName := include "barbican_api_endpoint_host_public" . }}
  {{- $rec := lookup "disco.stable.sap.cc/v1" "Record" .Release.Namespace $recName }}
  {{- if not (empty $rec) }}
    {{- fail (printf "tls.state is disabled but the disco Record %s still exists. Delete it and point %s to the ingress address by hand, then re-run." $recName $recName) }}
  {{- end }}
{{- end }}
{{- end }}
