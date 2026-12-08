{{/*
S3 restore sources, mirroring the writer's storages.s3 list in
common/mariadb/templates/config/_backup_config.yaml.tpl. Takes the root context
and returns YAML with a "sources" list; credentials are exposed to the sync pod
as env variables named <envPrefix>_ACCESS_KEY_ID, _SECRET_ACCESS_KEY and
_SSE_CUSTOMER_KEY.
*/}}
{{- define "sync.s3Sources" -}}
{{- $g := .Values.global -}}
{{- $region := $g.region -}}
{{- $awsRegion := dig "mariadb" "backup_v2" "aws" "region" "" $g -}}
{{- $awsEnabled := and (dig "mariadb" "backup_v2" "aws" "enabled" true $g) (ne $awsRegion "") -}}
{{- $cephEnabled := dig "mariadb" "backup_v2" "ceph_s3" "enabled" true $g -}}
{{- $cephTargets := dig "mariadb" "backup_v2" "ceph_s3" "targets" (list) $g -}}
{{- $cephSseDefault := dig "mariadb" "backup_v2" "ceph_s3" "sse_customer_key" "" $g -}}
{{- $sources := list -}}
{{- if $awsEnabled -}}
{{- $sources = append $sources (dict
      "name" (printf "aws-%s" $awsRegion)
      "region" $awsRegion
      "bucketName" (printf "mariadb-backup-%s" $region)
      "accessKeyID" (required "missing AWS Access Key ID" (dig "backup_v2" "aws_access_key_id" "" $g))
      "secretAccessKey" (required "missing AWS Secret Access Key" (dig "backup_v2" "aws_secret_access_key" "" $g))
      "sseCustomerKey" (required "missing AWS S3 SSE Customer Key" (dig "mariadb" "backup_v2" "aws" "sse_customer_key" "" $g))) -}}
{{- end -}}
{{- if $cephEnabled -}}
{{- range $t := $cephTargets -}}
{{- $tRegion := default $region $t.region -}}
{{- $sseKey := $cephSseDefault -}}
{{- if hasKey $t "sse_customer_key" }}{{ $sseKey = $t.sse_customer_key }}{{ end -}}
{{- $sources = append $sources (dict
      "name" (default (printf "ceph-%s" $tRegion) $t.name)
      "endpoint" (required "ceph_s3 target requires endpoint" $t.endpoint)
      "usePathStyle" (ternary $t.force_path_style true (hasKey $t "force_path_style"))
      "region" $tRegion
      "bucketName" (default (printf "mariadb-backup-%s" $region) $t.bucket_name)
      "accessKeyID" (required "ceph_s3 target requires aws_access_key_id" $t.aws_access_key_id)
      "secretAccessKey" (required "ceph_s3 target requires aws_secret_access_key" $t.aws_secret_access_key)
      "sseCustomerKey" $sseKey) -}}
{{- end -}}
{{- end -}}
{{- $prefixes := list -}}
{{- range $s := $sources -}}
{{- $_ := set $s "envPrefix" (printf "S3_%s" (regexReplaceAll "[^A-Za-z0-9]" $s.name "_" | upper)) -}}
{{- $prefixes = append $prefixes $s.envPrefix -}}
{{- end -}}
{{- if ne (len $prefixes) (len (uniq $prefixes)) -}}
{{- fail (printf "s3 sync source names map to duplicate env prefixes %v; make the names unique" $prefixes) -}}
{{- end -}}
{{- dict "sources" $sources | toYaml -}}
{{- end -}}

{{/*
Create the config map content for sync pod
*/}}
{{- define "sync.configmap" -}}
{{- $region := .root.Values.global.region -}}
{{- $sources := (include "sync.s3Sources" .root | fromYaml).sources -}}
region: {{ $region }}
loglevel: "info"
backup:
  service: "{{ .backup.name }}"
{{- if .root.Values.metisSync.swift.enabled }}
  swift:
    container: "mariadb-backup-{{ $region }}"
    creds:
      identityEndpoint:  "https://identity-3.{{ $region }}.cloud.sap/v3"
      user: "db_backup"
      userDomain: "Default"
      project: "master"
      projectDomain: "ccadmin"
{{- end }}
{{- if $sources }}
  s3:
{{- range $s := $sources }}
    - name: {{ $s.name | quote }}
{{- if $s.endpoint }}
      endpoint: {{ $s.endpoint | quote }}
      usePathStyle: {{ $s.usePathStyle }}
{{- end }}
      region: {{ $s.region | quote }}
      bucketName: {{ $s.bucketName | quote }}
      accessKeyIDEnv: "{{ $s.envPrefix }}_ACCESS_KEY_ID"
      secretAccessKeyEnv: "{{ $s.envPrefix }}_SECRET_ACCESS_KEY"
{{- if $s.sseCustomerKey }}
      sseCustomerAlgorithm: "AES256"
      sseCustomerKeyEnv: "{{ $s.envPrefix }}_SSE_CUSTOMER_KEY"
{{- end }}
{{- end }}
{{- end }}
replication:
  sourceDB:
    host: "{{ .backup.name }}-mariadb.{{ .backup.namespace }}"
    port: {{ .mariadb.port_public }}
  targetDB:
    host: "{{ .mariadb.name }}-mariadb.metis"
    port: {{ .mariadb.port_public }}
    user: "root"
  schemas:
  {{- range $db := .backup.databases }}
    - "{{$db}}"
  {{- end }}
  serverID: 998
  binlogMaxReconnectAttempts: {{ .common.binlog_max_reconnect_attempts }}
{{- end -}}
