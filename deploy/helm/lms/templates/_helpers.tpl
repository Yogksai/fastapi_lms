{{- define "lms.image" -}}
{{ .root.Values.image.prefix }}{{ .name }}:{{ .root.Values.image.tag }}
{{- end }}

{{- define "lms.env" -}}
envFrom:
- configMapRef:
    name: lms-config
- secretRef:
    name: lms-secret
{{- end }}
