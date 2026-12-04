{{/*
Create the config content for the sync pod. Rendered into a Secret because it
carries per-source S3 credentials.
*/}}
{{- define "sync.configmap" -}}
{{- $g := .root.Values.global -}}
{{- $region := $g.region -}}
{{- $awsRegion := dig "mariadb" "backup_v2" "aws" "region" "" $g -}}
{{- $awsEnabled := and (dig "mariadb" "backup_v2" "aws" "enabled" true $g) (ne $awsRegion "") -}}
{{- $cephEnabled := dig "mariadb" "backup_v2" "ceph_s3" "enabled" true $g -}}
{{- $cephTargets := dig "mariadb" "backup_v2" "ceph_s3" "targets" (list) $g -}}
{{- $cephSseDefault := dig "mariadb" "backup_v2" "ceph_s3" "sse_customer_key" "" $g -}}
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
{{- if or $awsEnabled (and $cephEnabled (gt (len $cephTargets) 0)) }}
  s3:
{{- if $awsEnabled }}
    - name: aws-{{ $awsRegion }}
      region: {{ $awsRegion }}
      bucketName: "mariadb-backup-{{ $region }}"
      awsAccessKeyID: {{ required "missing AWS Access Key ID" $g.backup_v2.aws_access_key_id | quote }}
      awsSecretAccessKey: {{ required "missing AWS Secret Access Key" $g.backup_v2.aws_secret_access_key | quote }}
      sseCustomerAlgorithm: "AES256"
      sseCustomerKey: {{ required "missing AWS S3 SSE Customer Key" (dig "mariadb" "backup_v2" "aws" "sse_customer_key" "" $g) | quote }}
{{- end }}
{{- if $cephEnabled }}
{{- range $t := $cephTargets }}
{{- $tRegion := default $region $t.region }}
    - name: {{ default (printf "ceph-%s" $tRegion) $t.name }}
      endpoint: {{ required "ceph_s3 target requires endpoint" $t.endpoint | quote }}
      usePathStyle: {{ if hasKey $t "force_path_style" }}{{ $t.force_path_style }}{{ else }}true{{ end }}
      region: {{ $tRegion }}
      bucketName: {{ $t.bucket_name | default (printf "mariadb-backup-%s" $region) | quote }}
      awsAccessKeyID: {{ required "ceph_s3 target requires aws_access_key_id" $t.aws_access_key_id | quote }}
      awsSecretAccessKey: {{ required "ceph_s3 target requires aws_secret_access_key" $t.aws_secret_access_key | quote }}
{{- $sseKey := $cephSseDefault }}
{{- if hasKey $t "sse_customer_key" }}{{ $sseKey = $t.sse_customer_key }}{{ end }}
{{- if $sseKey }}
      sseCustomerAlgorithm: "AES256"
      sseCustomerKey: {{ $sseKey | quote }}
{{- end }}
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
