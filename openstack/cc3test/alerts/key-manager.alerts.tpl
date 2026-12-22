groups:
- name: cc3test-keymanager.alerts
  rules:
  - alert: OpenstackBarbicanApiDown
    expr: |
        cc3test_status{service="barbican", type="api", phase="call"} == 0
    for: 16m
    labels:
      severity: critical
      support_group: identity
      service: "{{`{{ $labels.service }}`}}"
      context: "{{`{{ $labels.service }}`}}"
      meta: "Openstack Barbican API is down"
      persesDashboard: "https://perses.{{ .Values.global.region }}.{{ .Values.global.tld }}/projects/observability/dashboards/cc3test-api-status?var-service={{`{{ $labels.service }}`}}"
      playbook: "docs/support/playbook/barbican/alerts/cc3test-alert-api/"
      report: "cc3test/admin/object-storage/swift/containers/cc3test/objects/{{`{{ $labels.base64path }}`}}"
    annotations:
      description: "Openstack Barbican API is down"
      summary: "Openstack Barbican API is down"

  - alert: OpenstackBarbicanApiFlapping
    expr: |
        changes(cc3test_status{service="barbican", type="api", phase="call"}[30m]) > 8
    labels:
      severity: warning
      support_group: identity
      service: "{{`{{ $labels.service }}`}}"
      context: "{{`{{ $labels.service }}`}}"
      meta: "Openstack Barbican API is flapping"
      persesDashboard: "https://perses.{{ .Values.global.region }}.{{ .Values.global.tld }}/projects/observability/dashboards/cc3test-api-status?var-service={{`{{ $labels.service }}`}}"
      playbook: "docs/support/playbook/barbican/alerts/cc3test-alert-api/"
      report: "cc3test/admin/object-storage/swift/containers/cc3test/objects/{{`{{ $labels.base64path }}`}}"
    annotations:
      description: "Openstack Barbican API is flapping"
      summary: "Openstack Barbican API is flapping"

  - alert: OpenstackBarbicanCanaryCreateSecretDown
    expr: cc3test_status{service="barbican",name=~"TestKeyManager_create_secret", phase="call"} == 0
    for: 10m
    labels:
      severity: warning
      support_group: identity
      service: "{{`{{ $labels.service }}`}}"
      context: "{{`{{ $labels.service }}`}}"
      meta: "Openstack Barbican Canary is down, see report for more details"
      persesDashboard: "https://perses.{{ .Values.global.region }}.{{ .Values.global.tld }}/projects/observability/dashboards/cc3test-canary-status?var-service={{`{{ $labels.service }}`}}"
      playbook: "docs/support/playbook/barbican/alerts/cc3test-alert-store-secret/"
      report: "cc3test/admin/object-storage/swift/containers/cc3test/objects/{{`{{ $labels.base64path }}`}}"
    annotations:
      description: "Openstack Barbican Canary is down, see report for more details"
      summary: "Openstack Barbican Canary is down, see report for more details"

  - alert: OpenstackBarbicanCanaryCreateSecretFlapping
    expr: changes(cc3test_status{service="barbican",name=~"TestKeyManager_create_secret",phase="call"}[2h]) > 8
    for: 30m
    labels:
      severity: info
      support_group: identity
      service: "{{`{{ $labels.service }}`}}"
      context: "{{`{{ $labels.service }}`}}"
      meta: "Openstack Barbican Canary is flapping for 2 hours, see last three reports for more details"
      persesDashboard: "https://perses.{{ .Values.global.region }}.{{ .Values.global.tld }}/projects/observability/dashboards/cc3test-canary-status?var-service={{`{{ $labels.service }}`}}"
      playbook: "docs/support/playbook/barbican/alerts/cc3test-alert-store-secret/"
      report: "cc3test/admin/object-storage/swift/containers/cc3test/objects/{{`{{ $labels.base64path }}`}}"
    annotations:
      description: "Openstack Barbican Canary is flapping for 2 hours, see last three reports for more details"
      summary: "Openstack Barbican Canary is flapping for 2 hours, see last three reports for more details"

  - alert: OpenstackBarbicanContainerCreationFailed
    expr: cc3test_status{service="barbican",name=~"TestKeyManagerContainer_create_.*", phase="call"} == 0
    for: 10m
    labels:
      severity: warning
      support_group: identity
      service: "{{`{{ $labels.service }}`}}"
      context: "{{`{{ $labels.service }}`}}"
      meta: "Openstack Barbican Container Creation Failed, see report for more details"
      persesDashboard: "https://perses.{{ .Values.global.region }}.{{ .Values.global.tld }}/projects/observability/dashboards/cc3test-canary-status?var-service={{`{{ $labels.service }}`}}"
      playbook: "docs/support/playbook/barbican/alerts/cc3test-alert-store-secret/"
      report: "cc3test/admin/object-storage/swift/containers/cc3test/objects/{{`{{ $labels.base64path }}`}}"
    annotations:
      description: "Openstack Barbican Container Creation Failed, see report for more details"
      summary: "Openstack Barbican Container Creation Failed, see report for more details"

  - alert: OpenstackBarbicanContainerCreationFlapping
    expr: changes(cc3test_status{service="barbican",name=~"TestKeyManagerContainer_create_.*", phase="call"}[2h]) > 8
    for: 30m
    labels:
      severity: info
      support_group: identity
      tier: os
      service: "{{`{{ $labels.service }}`}}"
      context: "{{`{{ $labels.service }}`}}"
      meta: "Openstack Barbican Container Creation is flapping for 2 hours, see last three reports for more details"
      persesDashboard: "https://perses.{{ .Values.global.region }}.{{ .Values.global.tld }}/projects/observability/dashboards/cc3test-canary-status?var-service={{`{{ $labels.service }}`}}"
      playbook: "docs/support/playbook/barbican/alerts/cc3test-alert-store-secret/"
      report: "cc3test/admin/object-storage/swift/containers/cc3test/objects/{{`{{ $labels.base64path }}`}}"
    annotations:
      description: "Openstack Barbican Container Creation is flapping for 2 hours, see last three reports for more details"
      summary: "Openstack Barbican Container Creation is flapping for 2 hours, see last three reports for more details"
