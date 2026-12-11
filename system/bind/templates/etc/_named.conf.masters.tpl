{{- range $group, $ips := .Values.masters }}
masters {{ $group }} {
{{- range $ips }}
  {{ . }};
{{- end }}
};
{{- end }}
