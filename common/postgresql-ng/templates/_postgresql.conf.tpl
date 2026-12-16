# extension loading
shared_preload_libraries = '{{ include "postgresql-ng.shared-preload-libraries" . }}'
{{- range $k, $v := .Values.extensions }}
{{- range $k2, $v2 := $v }}
{{$k}}.{{$k2}} = {{$v2}}
{{- end }}
{{- end }}

# set default settings from a freshly generated postgresql.conf
listen_addresses = '*'
shared_buffers = 128MB
dynamic_shared_memory_type = posix
# created by the entrypoint; also used by the secrets-reloader sidecar (TLS)
unix_socket_directories = '/var/run/postgresql'
{{- if or .Values.tls.enabled .Values.global.postgresTLS.enabled }}
ssl = on
ssl_cert_file = '/var/run/postgresql-tls/tls.crt'
ssl_key_file = '/var/run/postgresql-tls/tls.key'
ssl_min_protocol_version = '{{ .Values.tls.minProtocolVersion }}'
# Only effective for TLSv1.2 (1.3 suites are fixed and strong): AEAD + PFS only.
ssl_ciphers = 'ECDHE+AESGCM:ECDHE+CHACHA20:!aNULL:!3DES:!MD5'
{{- end }}
max_wal_size = 1GB
min_wal_size = 80MB
log_timezone = 'Etc/UTC'
datestyle = 'iso, mdy'
timezone = 'Etc/UTC'
lc_messages = 'en_US.utf8'
lc_monetary = 'en_US.utf8'
lc_numeric = 'en_US.utf8'
lc_time = 'en_US.utf8'
default_text_search_config = 'pg_catalog.english'
password_encryption = 'scram-sha-256'

# settings which can be changed by helm values
# those are kept small on purpose to keep complexity small
log_min_duration_statement = {{ .Values.config.log_min_duration_statement }}
max_connections = {{.Values.config.max_connections }}
random_page_cost = {{.Values.config.random_page_cost }}
{{- if ge (.Values.postgresVersion | int) 16 }}
reserved_connections = 3 # used by metrics user to prevent blind flying
{{- end }}
