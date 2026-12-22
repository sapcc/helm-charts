[DEFAULT]
debug = {{.Values.debug}}
insecure_debug = {{.Values.insecure_debug}}
verbose = true

{{- with .Values.max_db_limit }}
max_db_limit = {{ . }}
{{- end }}

max_token_size = {{ .Values.api.token.max_token_size | default 255 }}

log_config_append = /etc/keystone/logging.conf
logging_context_format_string = %(process)d %(levelname)s %(name)s [%(request_id)s g%(global_request_id)s %(user_identity)s] %(instance)s%(message)s
logging_default_format_string = %(process)d %(levelname)s %(name)s [-] %(instance)s%(message)s
logging_exception_prefix = %(process)d ERROR %(name)s %(instance)s
logging_user_identity_format = usr %(user)s prj %(project)s dom %(domain)s usr-dom %(user_domain)s prj-dom %(project_domain)s

notification_format = {{ .Values.api.notifications.format | default "cadf" | quote }}
{{ range $message_type := .Values.api.notifications.opt_out }}
notification_opt_out = {{ $message_type }}
{{ end }}

{{- if hasKey .Values.api "default_tags"}}
{{- range $tag := .Values.api.default_tags }}
default_tag = {{ $tag }}
{{ end -}}
{{- else}}
{{- range $i, $az_long := .Values.global.availability_zones | default (list (printf "%sa" $.Values.global.region) (printf "%sb" $.Values.global.region)) }}
{{- $az := trimPrefix $.Values.global.region $az_long }}
default_tag = vc-{{ $az }}-0
{{ end -}}
{{ end -}}

{{- if .Values.api.auth }}
[auth]
{{- /*
Note: the federation-related methods must be in the beginning of the list.
This goes against the official keystone documentation.
This allows them to work even if the "external" method is present.
*/}}
methods = {{ if .Values.federation.oidc.enabled }}openid,{{ end }}{{ if .Values.federation.saml.enabled }}saml2,{{ end }}{{ .Values.api.auth.methods | default "password,token,application_credential" }}
{{ if .Values.api.auth.external }}external = {{ .Values.api.auth.external }}{{ end }}
{{ if .Values.api.auth.password }}password = {{ .Values.api.auth.password }}{{ end }}
{{ if .Values.api.auth.totp }}totp = {{ .Values.api.auth.totp }}{{ end }}
{{- end }}

{{- if hasKey .Values.global "api"}}
{{- if hasKey .Values.global.api "cc_password"}}
[cc_password]
url = {{ required "missing global.api.cc_password.url" .Values.global.api.cc_password.url }}
{{- end }}
{{- end }}
{{- if and .Values.doctor .Values.doctor.ignore }}

[cc_doctor]
ignore = {{ join ", " .Values.doctor.ignore }}
{{- end }}

[cc_repair_assignments]
user_tolerance_days = {{ .Values.cron.userToleranceDays }}

[cc_x509]
trusted_issuer = CN=SAP SSO CA G2,O=SAP SE,L=Walldorf,C=DE
user_domain_id_header: HTTP_X_USER_DOMAIN_ID
user_domain_name_header: HTTP_X_USER_DOMAIN_NAME

{{- if .Values.services.ingress.x509.trusted_issuer }}
[tokenless_auth]
trusted_issuer = {{ .Values.services.ingress.x509.trusted_issuer }}
issuer_attribute = {{ .Values.services.ingress.x509.issuer_attribute | default "SSL_CLIENT_I_DN" }}
protocol = x509
{{- end }}

{{ if .Values.api.oauth1 }}
[oauth1]
request_token_duration = {{ .Values.api.oauth1.request_token_duration | default "28800" }}
access_token_duration = {{ .Values.api.oauth1.access_token_duration | default "0" }}
{{- end }}

[cache]
{{- if and .Values.memcached.auth.username .Values.memcached.auth.password }}
backend = dogpile.cache.bmemcached
{{- else }}
backend = dogpile.cache.memcached
{{- end }}
{{- if .Values.global.is_global_region }}
memcache_servers = "{{ join "," .Values.memcached.server_ips_ports }}"
{{- else if .Values.memcached.host }}
memcache_servers = {{ .Values.memcached.host }}:{{.Values.memcached.port | default 11211}}
{{ else }}
memcache_servers = {{ include "keystone.memcached_host" . }}:{{.Values.memcached.port | default 11211}}
{{- end }}
config_prefix = cache.keystone
expiration_time = {{ .Values.cache.expiration_time | default 600 }}
enabled = true

# Directory containing Fernet keys used to encrypt and decrypt credentials
# stored in the credential backend. Fernet keys used to encrypt credentials
# have no relationship to Fernet keys used to encrypt Fernet tokens. Both sets
# of keys should be managed separately and require different rotation policies.
# Do not share this repository with the repository used to manage keys for
# Fernet tokens. (string value)
[credential]
key_repository = /credential-keys

[token]
provider = {{ .Values.api.token.provider | default "fernet" }}
expiration = {{ .Values.api.token.expiration | default 3600 }}
allow_expired_window = {{ .Values.api.token.allow_expired_window | default 28800 }}
cache_on_issue = true
cache_time = {{ .Values.api.token.cache_time | default 1800 }}

[revoke]
expiration_buffer = 3600

[fernet_tokens]
key_repository = /fernet-keys
max_active_keys = {{ .Values.api.fernet.maxActiveKeys | default 3 }}

[fernet_receipts]
key_repository = /fernet-keys
max_active_keys = {{ .Values.api.fernet.maxActiveKeys | default 3 }}

[access_rules_config]
rules_file = /etc/keystone/access_rules.json
permissive = true

[assignment]
driver = sql

[identity]
list_limit = {{ .Values.api.identity.list_limit | default 0 }}
default_domain_id = default
domain_specific_drivers_enabled = true
domain_configurations_from_database = true

[trust]
allow_redelegation = true

[resource]
admin_project_domain_name = {{ default "Default" .Values.api.cloudAdminDomainName }}
admin_project_name = {{ default "admin" .Values.api.cloudAdminProjectName }}
bootstrap_project_domain_name = Default
bootstrap_project_name = admin
project_name_url_safe = new
domain_name_url_safe = new

[security_compliance]
# Leave lockout_failure_attempts unset to disable account lockout.
# Consumers may still use old service-user passwords during rotation.
unique_last_password_count = 5
{{- if hasKey .Values "disable_user_account_days_inactive" }}
disable_user_account_days_inactive = {{ .Values.disable_user_account_days_inactive }}
{{- end }}

[oslo_middleware]
# When the pod terminates TLS directly there is no trusted proxy in front, so
# Forwarded/X-Forwarded-* headers supplied by clients must not be trusted.
enable_proxy_headers_parsing = {{ if include "keystone.tls.ingressActive" . }}true{{ else }}false{{ end }}

[oslo_policy]
# This option controls whether or not to enforce scope when evaluating
# policies. If ``True``, the scope of the token used in the request is compared
# to the ``scope_types`` of the policy being enforced. If the scopes do not
# match, an ``InvalidScope`` exception will be raised. If ``False``, a message
# will be logged informing operators that policies are being invoked with
# mismatching scope. (boolean value)
enforce_scope = false

policy_file = /etc/keystone/policy.yaml

[lifesaver]
enabled = {{ .Values.lifesaver.enabled }}
{{- if .Values.memcached.host }}
memcached = {{ .Values.memcached.host }}:{{ .Values.memcached.port | default 11211}}
{{ else }}
memcached = {{ include "keystone.memcached_host" . }}:{{ .Values.memcached.port | default 11211}}
{{- end }}
# deprecated
domain_whitelist = {{ .Values.lifesaver.domain_allowlist | default "Default, tempest" }}
# deprecated
user_whitelist = {{ .Values.lifesaver.user_allowlist | default "admin, keystone, nova, neutron, cinder, glance, designate, barbican, dashboard, manila, swift" }}

domain_allowlist = {{ .Values.lifesaver.domain_allowlist | default "Default, tempest" }}
user_allowlist = {{ .Values.lifesaver.user_allowlist | default "admin, keystone, nova, neutron, cinder, glance, designate, barbican, dashboard, manila, swift" }}
user_blocklist = {{ .Values.lifesaver.user_blocklist | default "" }}
# initial user credit
initial_credit = {{ .Values.lifesaver.initial_credit | default 500 }}
# how often do we refill credit
refill_seconds = {{ .Values.lifesaver.refill_seconds | default 1 }}
# and with what amount
refill_amount = {{ .Values.lifesaver.refill_amount | default 5 }}
# cost of each status
status_cost = {{ .Values.lifesaver.status_cost | default "default:1,401:10,403:5,404:0,429:0" }}
# Credit deducted when token or S3/EC2 credential validation fails.
token_cost = {{ .Values.lifesaver.token_cost | default "default:1,401:10,403:5,404:10,429:0" }}

{{- if .Values.cors.enabled }}
[cors]
allowed_origin = {{ .Values.cors.allowed_origin | default "*"}}
allow_credentials = true
expose_headers = Content-Type,Cache-Control,Content-Language,Expires,Last-Modified,Pragma,X-Auth-Token,X-Openstack-Request-Id,X-Subject-Token
allow_headers = Content-Type,Cache-Control,Content-Language,Expires,Last-Modified,Pragma,X-Auth-Token,X-Openstack-Request-Id,X-Subject-Token,X-Project-Id,X-Project-Name,X-Project-Domain-Id,X-Project-Domain-Name,X-Domain-Id,X-Domain-Name,X-User-Id,X-User-Name,X-User-Domain-name
{{- end }}
{{- if or .Values.federation.oidc.enabled .Values.federation.saml.enabled }}
[federation]
{{- if and .Values.federation.oidc.enabled (not .Values.federation.saml.enabled) }}
remote_id_attribute = HTTP_OIDC_ISS
{{- else if and .Values.federation.saml.enabled (not .Values.federation.oidc.enabled) }}
remote_id_attribute = Shib-Identity-Provider
{{- else }}
# Both OIDC and SAML are enabled; remote_id_attribute is set per-protocol
# via the federation protocol configuration in Keystone, not globally.
# Default to OIDC here; SAML uses Shib-Identity-Provider via protocol config.
remote_id_attribute = HTTP_OIDC_ISS
{{- end }}
trusted_dashboard = https://dashboard.{{ .Values.global.region }}.cloud.sap/verify-auth-token
{{- if .Values.debug }}
trusted_dashboard = http://localhost:4001/verify-auth-token
trusted_dashboard = https://localhost:4001/verify-auth-token
trusted_dashboard = http://127.0.0.1:4001/verify-auth-token
trusted_dashboard = https://127.0.0.1:4001/verify-auth-token
{{- end }}
{{- range .Values.federation.additional_trusted_dashboards }}
trusted_dashboard = {{ . }}
{{- end }}
{{- end }}
