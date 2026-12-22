- name: RAILS_ENV
  value: {{ .Values.rails_env | quote }}
- name: ENFORCE_NATURAL_USER_LOGIN
  value: {{ .Values.enforce_natural_user_login | quote }}
- name: HAS_KEYSTONE_ROUTER
  value: {{ .Values.has_keystone_router | quote }}
- name: MONSOON_DASHBOARD_REGION
  value: {{ .Values.monsoon_dashboard_region | quote }}
- name: MONSOON_DASHBOARD_LANDSCAPE
  value: {{ .Values.monsoon_dashboard_landscape | quote }}
- name: LIMES_MAIL_SERVER_API_ENDPOINT
  value: {{ .Values.limes_mail_server_endpoint | quote }}
- name: MONSOON_DASHBOARD_AVATAR_URL
  value: {{ .Values.monsoon_dashboard_avatar_url | quote }}
- name: MONSOON_DASHBOARD_CAM_URL
  value: {{ .Values.monsoon_dashboard_cam_url | quote }}
{{- if .Values.monsoon_openstack_auth_api_endpoint }}
- name: MONSOON_OPENSTACK_AUTH_API_ENDPOINT
  value: {{ .Values.monsoon_openstack_auth_api_endpoint | quote }}
{{ else }}
- name: MONSOON_OPENSTACK_AUTH_API_ENDPOINT
  value: {{ include "keystone_url" . | quote }}
{{- end }}
- name: MONSOON_OPENSTACK_AUTH_API_PUBLIC_ENDPOINT
  value: {{ .Values.keystone_public_endpoint | default (printf "https://identity-3.%s.%s/v3/auth/tokens" .Values.global.region .Values.global.tld) | quote }}
- name: MONSOON_OPENSTACK_AUTH_API_USERID
  value: {{ .Values.monsoon_openstack_auth_api_userid | quote }}
- name: MONSOON_OPENSTACK_AUTH_API_PASSWORD
  valueFrom: { secretKeyRef:    { name: elektra-secrets, key: monsoon.openstack.auth.api.password } }
- name: APP_CRED_ID
  valueFrom: { secretKeyRef:    { name: elektra-secrets, key: app_cred_id, optional: true } }
- name: APP_CRED_SECRET
  valueFrom: { secretKeyRef:    { name: elektra-secrets, key: app_cred_secret, optional: true } }
- name: MONSOON_OPENSTACK_AUTH_API_DOMAIN
  value: {{ .Values.monsoon_openstack_auth_api_domain | quote }}
- name: MONSOON_OPENSTACK_PASSWORD_AUTH_ALLOWED
  value: {{ .Values.monsoon_openstack_password_auth_allowed | quote }}
- name: TWO_FACTOR_AUTHENTICATION
  value: {{ .Values.two_factor_authentication | quote }}
- name: TWO_FACTOR_RADIUS_SERVERS
  value: {{ .Values.two_factor_radius_servers | quote }}
- name: TWO_FACTOR_RADIUS_SECRET
  valueFrom: { secretKeyRef:    { name: elektra-secrets, key: two-factor-radius-secret } }
- name: TWO_FACTOR_AUTH_DOMAINS
  value: {{ .Values.two_factor_auth_domains | quote }}
- name: MONSOON_DB_NAME
  value: {{ .Values.postgresql.database_name | default "monsoon-dashboard_production" | quote }}
- name: MONSOON_DB_USER
  value: {{ .Values.postgresql.user | quote }}
- name: MONSOON_DB_PASSWORD
  valueFrom:
    secretKeyRef:
      name: '{{ $.Release.Name }}-pguser-{{ .Values.postgresql.user }}'
      key: 'postgres-password'
- name: MONSOON_RAILS_SECRET_TOKEN
  valueFrom: { secretKeyRef:    { name: elektra-token, key: token } }
{{- if .Values.sentryDSN }}
- name: SENTRY_DSN
{{- if eq .Values.sentryDSN "auto" }}
  valueFrom: { secretKeyRef:    { name: sentry, key: elektra.DSN } }
{{- else }}
  valueFrom: { secretKeyRef:    { name: elektra-secrets, key: sentryDSN } }
{{- end }}
{{- end }}
- name: DOMAIN_MASTERDATA_INHERITANCE_BLACKLIST
  value: hcp03,monsoon3
- name: CEREBRO_CUSTOM_ENDPOINT
  value: {{ .Values.cerebro_custom_endpoint | quote }}
- name: FEEDBACK_RECIPIENT_EMAIL
  value: {{ .Values.feedback_recipient_email | quote }}
- name: SSO_PRECHECK_ENABLED
  value: {{ .Values.sso_precheck_enabled | quote }}  
- name: IS_KEPPEL_SWIFT_REGION
  value: {{ .Values.is_keppel_swift_region | quote}}
- name: FEDERATION_WEBSSO_URL_TEMPLATE
  value: {{ .Values.federation_websso_url_template | quote }}

  
