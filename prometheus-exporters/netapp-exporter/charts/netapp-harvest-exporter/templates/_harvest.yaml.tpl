Defaults:
  auth_style: basic_auth
  credentials_file: /opt/harvest/credentials.yaml
  use_insecure_tls: true
  exporters:
    - prom1
Exporters:
  prom1:
    exporter: Prometheus
    global_prefix: netapp_
    port: 13000
Pollers:
  ${FILER_NAME}:
    addr: ${FILER_ADDR}
    datacenter: ${FILER_AZ}
    labels:
      - availability_zone: ${FILER_AZ}
      - filer: ${FILER_NAME}
      - host: ${FILER_HOST}
    collectors:
      - Rest:
        - limited.yaml
      - RestPerf:
        - limited.yaml
      {{- if eq .Values.global.region "qa-de-1" }}
      - Ems
      {{- end }}
