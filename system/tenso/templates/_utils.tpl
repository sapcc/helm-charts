{{- define "openstack_region" -}}
  {{ .Values.tenso.openstack_region | default .Values.global.region }}
{{- end -}}

{{- define "tenso_image" -}}
  {{ $.Values.global.registry }}/tenso:{{ $.Values.tenso.image_tag | required ".Values.tenso.image_tag is missing" }}
{{- end -}}

{{- define "tenso_environment" }}
- name:  TENSO_DEBUG
  value: 'false'
- name:  OS_AUTH_URL
  value: "https://identity-3.{{ include "openstack_region" $ }}.{{ $.Values.global.tld }}/v3"
- name:  OS_AUTH_VERSION
  value: '3'
- name:  OS_IDENTITY_API_VERSION
  value: '3'
- name:  OS_INTERFACE
  value: public # Tenso lives in scaleout and thus needs to go through the public API endpoints
- name:  OS_PASSWORD
  valueFrom:
    secretKeyRef:
      name: tenso-secret
      key: service_user_password
- name:  OS_PROJECT_DOMAIN_NAME
  value: 'ccadmin'
- name:  OS_PROJECT_NAME
  value: 'master'
- name:  OS_REGION_NAME
  value: {{ quote (include "openstack_region" $) }}
- name:  OS_USER_DOMAIN_NAME
  value: 'Default'
- name:  OS_USERNAME
  value: 'tenso'
- name:  TENSO_API_LISTEN_ADDRESS
  value: ':80'
- name: TENSO_AWX_WORKFLOW_SWIFT_CONTAINER
  value: tenso-awx-workflow-events
- name:  TENSO_DB_USERNAME
  value: 'tenso'
- name:  TENSO_DB_PASSWORD
  valueFrom:
    secretKeyRef:
      name: '{{ $.Release.Name }}-pguser-tenso'
      key: 'postgres-password'
- name: TENSO_DB_HOSTNAME
  value: "{{ .Release.Name }}-postgresql"
- name: TENSO_DB_CONNECTION_OPTIONS
  value: 'sslmode=disable'
- name: TENSO_HELM_DEPLOYMENT_LOGSTASH_HOST
  value: {{ quote $.Values.tenso.elk_logstash_host }}
- name: TENSO_HELM_DEPLOYMENT_SWIFT_CONTAINER
  value: tenso-deployment-events
- name: TENSO_OSLO_POLICY_PATH
  value: '/etc/tenso/policy.json'
- name: TENSO_ROUTES
  value: >
    helm-deployment-from-concourse.v1 -> helm-deployment-to-elk.v1,
    helm-deployment-from-concourse.v1 -> helm-deployment-to-swift.v1,
    terraform-deployment-from-concourse.v1 -> terraform-deployment-to-swift.v1,
    infra-workflow-from-awx.v1 -> infra-workflow-to-swift.v1,
    helm-deployment-from-greenhouse-plugin.v1 -> helm-deployment-to-swift.v1,
    svm-migration-from-mcp.v1 -> svm-migration-to-swift.v1,
    {{- if .Values.tenso.servicenow.secrets }}
    helm-deployment-from-concourse.v1 -> helm-deployment-to-servicenow.v1,
    terraform-deployment-from-concourse.v1 -> terraform-deployment-to-servicenow.v1,
    infra-workflow-from-awx.v1 -> infra-workflow-to-servicenow.v1,
    active-directory-deployment-from-concourse.v1 -> active-directory-deployment-to-servicenow.v1,
    active-directory-deployment-from-concourse.v2 -> active-directory-deployment-to-servicenow.v1,
    helm-deployment-from-greenhouse-plugin.v1 -> helm-deployment-to-servicenow.v1,
    svm-migration-from-mcp.v1 -> svm-migration-to-servicenow.v1,
    {{- end }}
{{- if .Values.tenso.servicenow.secrets }}
- name:  TENSO_SERVICENOW_MAPPING_CONFIG_PATH
  value: /etc/tenso/servicenow-mapping.yaml
- name:  TENSO_TERRAFORM_DEPLOYMENT_SWIFT_CONTAINER
  value: tenso-terraform-deployment-events
{{- end }}
- name: TENSO_SVM_MIGRATION_SWIFT_CONTAINER
  value: tenso-svm-migration-events
- name:  TENSO_WORKER_LISTEN_ADDRESS
  value: ':80'
- name: TENSO_HELM_DEPLOYMENT_CLUSTER_REGEX
  valueFrom:
    configMapKeyRef:
      name: tenso-auto
      key: helm_deployment_cluster_regex
- name: TENSO_REGION_REGEX
  valueFrom:
    configMapKeyRef:
      name: tenso-auto
      key: region_regex
- name: TENSO_AWX_WORKFLOW_AZ_REGEX
  valueFrom:
    configMapKeyRef:
      name: tenso-auto
      key: awx_workflow_az_regex
{{- end -}}
