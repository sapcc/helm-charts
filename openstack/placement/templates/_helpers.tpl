{{- define "placement.job_name" }}
  {{- $name := index . 1 }}
  {{- $skipHash := false }}
  {{- if gt (len .) 2 }}
    {{- $skipHash = index . 2 }}
  {{- end }}
  {{- with index . 0 }}
    {{- $hash := "" }}
    {{- if not $skipHash }}
      {{- $job := printf "placement.%s_job" ($name | replace "-" "_") }}
      {{- $content := list (tuple . true | include $job) (include (print .Template.BasePath "/etc-configmap.yaml") .) (include (print .Template.BasePath "/secrets.yaml") .) (include "proxysql_secret" .) }}
      {{- $hash = $content | join "\n" | sha256sum }}
    {{- end }}
{{- .Release.Name }}-{{ $name }}-{{ substr 0 4 $hash }}-{{ .Values.imageVersion | required "Please set .imageVersion or similar" }}
  {{- end }}
{{- end }}

{{- define "placement.helpers.db_suffix" }}
  {{- if eq .Values.dbType "mariadb" }}
    {{- print "mariadb" }}
  {{- else if eq .Values.dbType "pxc-db" }}
    {{- print "db-haproxy" }}
  {{- else }}
    {{- fail (print "Unsupported database type in .Values.dbType") }}
  {{- end }}
{{- end }}

{{- define "placement.helpers.db_service_name" }}
  {{- $dbConfig := dict }}
  {{- if .Values.databaseOverride }}
    {{- $dbConfig = get .Values .Values.databaseOverride }}
    {{- if not $dbConfig }}
      {{- fail (printf "No database config found for override: %s, check your .Values.%s" .Values.databaseOverride .Values.databaseOverride) }}
    {{- end }}
  {{- else }}
    {{- if eq .Values.dbType "mariadb" }}
      {{- $dbConfig = .Values.mariadb }}
    {{- else if eq .Values.dbType "pxc-db" }}
      {{- $dbConfig = .Values.pxc_db }}
    {{- else }}
      {{- fail (print "Unsupported database type in .Values.dbType") }}
    {{- end }}
  {{- end }}
  {{- printf "%s-%s" $dbConfig.name (include "placement.helpers.db_suffix" .) -}}
{{- end }}

{{- define "placement.helpers.db_url" -}}
  {{- $dbConfig := dict }}
  {{- if .Values.databaseOverride }}
    {{- $dbConfig = get .Values .Values.databaseOverride }}
    {{- if not $dbConfig }}
      {{- fail (printf "No database config found for override: %s, check your .Values.%s" .Values.databaseOverride .Values.databaseOverride) }}
    {{- end }}
  {{- else }}
    {{- if eq .Values.dbType "mariadb" }}
      {{- $dbConfig = .Values.mariadb }}
    {{- else if eq .Values.dbType "pxc-db" }}
      {{- $dbConfig = .Values.pxc_db }}
    {{- else }}
      {{- fail (print "Unsupported database type in .Values.dbType") }}
    {{- end }}
  {{- end }}
  {{- $context := dict "target" $dbConfig.name "defaultUser" $dbConfig.defaultUser "users" $dbConfig.users }}
  {{- tuple . .Values.dbName (include "placement.helpers.default_db_user" $context) (include "placement.helpers.default_user_password" $context) $dbConfig.name .Values.dbType | include "utils.db_url" }}
{{- end }}

{{- /*
Helper function to fetch a value (e.g., password, name, user) from a user object in a users map.
Params:
  .target: the target (e.g., placement)
  .users: the users map
  .defaultUser: the defaultUser value
  .key: the key to fetch from the user object (e.g., "password", "name", "user")
*/ -}}
{{- define "placement.helpers.default_user_value" }}
  {{- $target := .target | lower }}
  {{- $users := .users }}
  {{- $defaultUser := .defaultUser }}
  {{- $key := .key }}
  {{- if not $users }}
    {{ fail (printf "No users map defined for target '%s'. Check your values for .users." $target) }}
  {{- end }}
  {{- if not $defaultUser }}
    {{ fail (printf "No defaultUser defined for target '%s'. Check your values for .defaultUser." $target) }}
  {{- end }}
  {{- $user := index $users $defaultUser }}
  {{- if not $user }}
    {{ fail (printf "No user '%s' found in users map for target '%s'. Check your .users for a key '%s'." $defaultUser $target $defaultUser) }}
  {{- end }}
  {{- if not (hasKey $user $key) }}
    {{ fail (printf "No key '%s' for user '%s' in users map for target '%s'. Check your .users['%s'] for a key '%s'." $key $defaultUser $target $defaultUser $key) }}
  {{- end }}
  {{- index $user $key }}
{{- end }}

{{- define "placement.helpers.default_user_password" }}
  {{- $params := dict "target" .target "users" .users "defaultUser" .defaultUser "key" "password" }}
  {{- include "placement.helpers.default_user_value" $params }}
{{- end }}

{{- define "placement.helpers.default_db_user" }}
  {{- $params := dict "target" .target "users" .users "defaultUser" .defaultUser "key" "name" }}
  {{- include "placement.helpers.default_user_value" $params }}
{{- end }}

{{- define "placement.helpers.default_service_user_username" }}
  {{- $su := .Values.service_users }}
  {{- $params := dict "target" "service_users" "users" $su.users "defaultUser" $su.defaultUser "key" "username" }}
  {{- include "placement.helpers.default_user_value" $params }}
{{- end }}

{{- define "placement.helpers.default_service_user_password" }}
  {{- $su := .Values.service_users }}
  {{- $params := dict "target" "service_users" "users" $su.users "defaultUser" $su.defaultUser "key" "password" }}
  {{- include "placement.helpers.default_user_value" $params }}
{{- end }}
