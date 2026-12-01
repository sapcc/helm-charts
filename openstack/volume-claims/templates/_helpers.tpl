{{- define "volume-claims.accessMode" -}}
{{- if has .Values.global.region (list "eu-de-3" "qa-de-8") -}}
ReadWriteOnce
{{- else -}}
ReadWriteMany
{{- end -}}
{{- end -}}

{{/*
volume-claims.render — gate a PVC by the optional onlyClaims filter.
Call: {{- if include "volume-claims.render" (list . "db-manila-pvclaim") }}
Returns non-empty (truthy) when onlyClaims is empty (render everything, default)
OR the given claim name is in .Values.onlyClaims. This composes WITH each
template's own region condition; it does not replace it.
*/}}
{{- define "volume-claims.render" -}}
{{- $root := index . 0 -}}
{{- $name := index . 1 -}}
{{- if or (empty $root.Values.onlyClaims) (has $name $root.Values.onlyClaims) -}}
true
{{- end -}}
{{- end -}}

