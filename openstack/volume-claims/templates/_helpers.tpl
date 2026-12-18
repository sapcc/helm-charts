{{- define "volume-claims.accessMode" -}}
{{- if has .Values.global.region (list "eu-de-3" "qa-de-8") -}}
ReadWriteOnce
{{- else -}}
ReadWriteMany
{{- end -}}
{{- end -}}

{{/*
volume-claims.render — truthy if a PVC should render, given onlyClaims/excludeClaims.
Call: {{- if include "volume-claims.render" (list . "db-manila-pvclaim") }}
Compose with (does not replace) each template's own region condition.
*/}}
{{- define "volume-claims.render" -}}
{{- $root := index . 0 -}}
{{- $name := index . 1 -}}
{{- $allowed := or (empty $root.Values.onlyClaims) (has $name $root.Values.onlyClaims) -}}
{{- $blocked := and $root.Values.excludeClaims (has $name $root.Values.excludeClaims) -}}
{{- if and $allowed (not $blocked) -}}
true
{{- end -}}
{{- end -}}

