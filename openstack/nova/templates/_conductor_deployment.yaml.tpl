{{- define "nova.conductor_deployment" }}
{{- $conductorArgs := index . 1 }}
{{- $name := $conductorArgs.name | required "'name' is required" }}
{{- $replicas := $conductorArgs.replicas | required "'replicas' is required" }}
{{- $conductorConfig := $conductorArgs.config_file | required "'config_file' is required" }}
{{- $dependencies := $conductorArgs.dependencies | required "'depenencies' is required" }}
{{- $configMapKey := $conductorArgs.config_map_key | required "'config_map_key' is required" }}
{{- $secretKeys := $conductorArgs.secret_keys | required "'secret_keys' is required" }}
{{- with index . 0 }}
{{- $statsdEnabled := dig "DEFAULT" "statsd_enabled" nil $conductorConfig }}
{{- $statsdPort := dig "DEFAULT" "statsd_port" nil $conductorConfig | required "'config_file.DEFAULT.statsd_port' is required" }}
{{- $workers := dig "conductor" "workers" nil $conductorConfig | required "'config_file.conductor.workers' is required" }}
{{- $gracefulShutdownTimeout := dig "DEFAULT" "graceful_shutdown_timeout" .Values.defaults.default.graceful_shutdown_timeout $conductorConfig }}
kind: Deployment
apiVersion: apps/v1

metadata:
  name: {{ $name }}
  labels:
    system: openstack
    type: backend
    component: nova
  {{- if .Values.vpa.set_main_container }}
  annotations:
    vpa-butler.cloud.sap/main-container: nova-conductor
  {{- end }}
spec:
  replicas: {{ $replicas }}
  revisionHistoryLimit: {{ .Values.pod.lifecycle.upgrades.deployments.revision_history }}
  {{- $strategy := dig "conductor" "podReplacementStrategy" .Values.pod.lifecycle.upgrades.deployments.podReplacementStrategy .Values.pod.lifecycle.upgrades.deployments.overrides }}
  strategy:
    type: {{ $strategy }}
    {{- if eq $strategy "RollingUpdate" }}
    rollingUpdate:
      maxUnavailable: {{ .Values.pod.lifecycle.upgrades.deployments.rollingUpdate.maxUnavailable }}
      maxSurge: {{ .Values.pod.lifecycle.upgrades.deployments.rollingUpdate.maxSurge }}
    {{- end }}
  selector:
    matchLabels:
      name: nova-conductor
  template:
    metadata:
      labels:
        name: nova-conductor
        alert-tier: os
        alert-service: nova
        {{- tuple . "nova" "conductor" | include "helm-toolkit.snippets.kubernetes_metadata_labels" | nindent 8 }}
        {{- include "utils.topology.pod_label" . | indent 8 }}
      annotations:
        {{- if or $statsdEnabled .Values.proxysql.mode }}
        prometheus.io/scrape: "true"
        prometheus.io/targets: {{ required ".Values.alerts.prometheus missing" .Values.alerts.prometheus | quote }}
        {{- end }}
        {{- include "utils.linkerd.pod_and_service_annotation" . | indent 8 }}
        configmap-etc-hash: {{ include (print .Template.BasePath "/etc-configmap.yaml") . | sha256sum }}
        secret-etc-hash: {{ include (print .Template.BasePath "/etc-secret.yaml") . | sha256sum }}
    spec:
      {{- if .Values.rbac.enabled }}
      serviceAccountName: {{ .Release.Name }}
      {{- end }}
      {{- tuple . "nova" "conductor" | include "kubernetes_pod_anti_affinity" | nindent 6 }}
      {{- include "utils.proxysql.pod_settings" . | nindent 6 }}
      {{- tuple . (dict "name" "nova-conductor") | include "utils.topology.constraints" | indent 6 }}
      terminationGracePeriodSeconds: {{ add $gracefulShutdownTimeout 5 }}
      hostname: nova-conductor
      initContainers:
      {{- tuple . $dependencies | include "utils.snippets.kubernetes_entrypoint_init_container" | indent 6 }}
      {{- if .Values.proxysql.native_sidecar }}
      {{- tuple . $workers | include "utils.proxysql.container" | indent 6 }}
      {{- end }}
      containers:
        - name: nova-conductor
          image: {{ tuple . "conductor" | include "container_image_nova" }}
          imagePullPolicy: IfNotPresent
          command:
            - nova-conductor
          env:
            {{- if .Values.sentry.enabled }}
            - name: SENTRY_DSN
              valueFrom:
                secretKeyRef:
                  name: sentry
                  key: {{ .Chart.Name }}.DSN.python
            {{- end }}
            {{- if .Values.python_warnings}}
            - name: PYTHONWARNINGS
              value: {{ .Values.python_warnings | quote }}
            {{- end }}
            {{- include "utils.trust_bundle.env" . | indent 12 }}
          livenessProbe:
            exec:
              command: ["openstack-agent-liveness", "--component", "nova", "--config-file", "/etc/nova/nova.conf", "--config-file", "/etc/nova/nova.conf.d/keystoneauth-secrets.conf", "--token_cache_file", "/tmp/liveness-token.cache"]
            initialDelaySeconds: 60
            periodSeconds: 60
            timeoutSeconds: 20
          {{- if .Values.pod.resources.conductor }}
          resources:
{{ toYaml .Values.pod.resources.conductor | indent 12 }}
          {{- end }}
          volumeMounts:
          - mountPath: /etc/nova
            name: nova-etc
          {{- include "utils.proxysql.volume_mount" . | indent 10 }}
          {{- include "utils.trust_bundle.volume_mount" . | indent 10 }}
        {{- if not .Values.proxysql.native_sidecar }}
        {{- tuple . $workers | include "utils.proxysql.container" | indent 8 }}
        {{- end }}
        {{- if $statsdEnabled }}
        - name: statsd
          image: {{ required ".Values.global.registry is missing" .Values.global.registry }}/{{ required ".Values.statsd.image is missing" .Values.statsd.image }}:{{ required ".Values.statsd.imageTag is missing" .Values.statsd.imageTag }}
          imagePullPolicy: IfNotPresent
          args: [ --statsd.mapping-config=/etc/statsd/statsd-exporter.yaml ]
          ports:
          - name: statsd
            containerPort: {{ $statsdPort }}
            protocol: UDP
          - name: metrics
            containerPort: 9102
          volumeMounts:
          - name: statsd-etc
            mountPath: /etc/statsd/statsd-exporter.yaml
            subPath: statsd-exporter.yaml
            readOnly: true
        {{- end }}
      volumes:
      - name: nova-etc
        projected:
          sources:
          - configMap:
              name: nova-etc
              items:
              - key:  nova.conf
                path: nova.conf
              - key:  {{ $configMapKey }}
                path: nova-conductor.conf
              - key:  logging.ini
                path: logging.ini
          - secret:
              name: nova-etc
              items:
              - key: api-db.conf
                path: nova.conf.d/api-db.conf
              {{- range $secretKey := $secretKeys }}
              - key: {{ $secretKey }}
                path: nova.conf.d/{{ $secretKey }}
              {{- end }}
              - key: keystoneauth-secrets.conf
                path: nova.conf.d/keystoneauth-secrets.conf
              {{- if .Values.osprofiler.enabled }}
              - key: osprofiler.conf
                path: nova.conf.d/osprofiler.conf
              {{- end }}
      {{- if $statsdEnabled }}
      - name: statsd-etc
        projected:
          sources:
          - configMap:
              name: nova-etc
              items:
              - key:  statsd-exporter.yaml
                path: statsd-exporter.yaml
      {{- end }}
      {{- include "utils.proxysql.volumes" . | indent 6 }}
      {{- include "utils.trust_bundle.volumes" . | indent 6 }}
{{- end }}
{{- end }}
