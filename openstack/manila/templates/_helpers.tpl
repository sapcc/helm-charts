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
- keystone: auth_url comes from utils' keystone_api_url_internal helper, which
  resolves to the public URL by default (keystone may run in a different
  cluster, where the in-cluster svc endpoint is unreachable). To use the
  internal svc endpoint instead, set utils.keystone_api.internal.protocol/port
  (http/5000) and .host (e.g. keystone.monsoon3.svc.cluster.local) in the
  regional values.
*/}}
{{- define "neutron_api_endpoint_host_internal" -}}
neutron-server.{{ .Values.neutronNamespace }}.svc.{{ .Values.global.clusterDNSSearchDomain | required "missing value for .Values.global.clusterDNSSearchDomain" }}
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
