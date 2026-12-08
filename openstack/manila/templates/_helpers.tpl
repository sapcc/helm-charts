{{- define "manila_type_seed.specs" }}
driver_handles_share_servers: true
snapshot_support: true
{{- end }}

{{/*
Define the Manila API dependency services for kubernetes-entrypoint init container
memcached is being used only by API via keystoneauth
*/}}
{{- define "manila.api_service_dependencies" }}
  {{- template "manila.db_service" . }},{{ template "manila.rabbitmq_service" . }},{{ template "manila.memcached_service" . }}
{{- end }}

{{/*
Define the Manila dependency services for kubernetes-entrypoint init container
*/}}
{{- define "manila.service_dependencies" }}
  {{- template "manila.db_service" . }},{{ template "manila.rabbitmq_service" . }}
{{- end }}

{{- define "manila.db_service" }}
  {{- include "utils.db_host" . }}
{{- end }}

{{- define "manila.rabbitmq_service" }}
  {{- .Release.Name }}-rabbitmq
{{- end }}

{{- define "manila.memcached_service" }}
  {{- .Release.Name }}-memcached
{{- end }}

{{/*
keystone/neutron may live elsewhere than manila's namespace.
- neutron: pinned to .Values.neutronNamespace (dedicated namespace, same cluster).
- keystone: keystone_api_endpoint_url_internal is the internal auth_url. It
  resolves to the public URL by default (keystone may run in a different
  cluster, where the in-cluster svc endpoint is unreachable). Set
  global.keystone_internal_is_public: false in the regional values to revert to
  the internal svc URL pinned to .Values.keystoneNamespace.
  (Mirrors ADR-504 utils PR #13357, kept local so no utils bump is needed and both
  worlds can coexist per region.)
*/}}
{{- define "neutron_api_endpoint_host_internal" -}}
neutron-server.{{ .Values.neutronNamespace }}.svc.{{ .Values.global.clusterDNSSearchDomain | required "missing value for .Values.global.clusterDNSSearchDomain" }}
{{- end -}}
{{- define "keystone_api_endpoint_url_internal" -}}
{{- if eq (.Values.global.keystone_internal_is_public | toString) "false" -}}
{{ .Values.global.keystone_api_endpoint_protocol_internal | default "http" }}://keystone.{{ .Values.keystoneNamespace }}.svc.{{ .Values.global.clusterDNSSearchDomain | required "missing value for .Values.global.clusterDNSSearchDomain" }}:{{ .Values.global.keystone_api_port_internal | default 5000 }}/v3
{{- else -}}
{{ .Values.global.keystone_api_endpoint_protocol_public | default "https" }}://{{ include "keystone_api_endpoint_host_public" . }}/v3
{{- end -}}
{{- end -}}


{{- define "job_name" }}
  {{- $name := index . 1 }}
  {{- with index . 0 }}
    {{- $bin := include (print .Template.BasePath "/bin/_db_migrate.sh.tpl") . }}
    {{- $all := list $bin
          (include (print .Template.BasePath "/etc-configmap.yaml") .)
          (include (print .Template.BasePath "/secrets.yaml") .)
          (include "utils.proxysql.job_pod_settings" .)
          (include "utils.proxysql.volume_mount" .)
          (include "utils.proxysql.container" .)
          (include "utils.proxysql.volumes" .)
          (tuple . (dict) | include "utils.snippets.kubernetes_entrypoint_init_container")
      | join "\n" }}
    {{- $hash := empty .Values.proxysql.mode | ternary $bin $all | sha256sum }}
{{- .Release.Name }}-{{ $name }}-{{ substr 0 4 $hash }}-{{ .Values.loci.imageVersion | required "Please set manila.loci.imageVersion" }}
  {{- end }}
{{- end }}

{{- define "manila.reloader.secrets" -}}
{{- $ctx := .ctx -}}
{{- $names := list (printf "%s-secrets" $ctx.Release.Name) -}}
{{- if $ctx.Values.proxysql.mode -}}
{{- $names = append $names (printf "%s-proxysql-etc" $ctx.Release.Name) -}}
{{- end -}}
{{- $names | join "," -}}
{{- end }}
