{{/*
Short hash of the machine template image string.

Used as a suffix on IroncoreMetalMachineTemplate object names so that
any change to the image rotates the template's name. KubeadmControlPlane
and MachineDeployment detect the rotation via infrastructureRef.name and
trigger a rolling update automatically.

Per-cluster override: set cluster.machineTemplateImage to use a
different image for a specific cluster. Falls back to
.Values.machineTemplate.image.

Call with a dict: include "cc-runtime-cluster.imageHash" (dict "image" $image)

See system/cc-runtime-cluster/docs/issue-1277-automate-image-rollout.md
for background.
*/}}
{{- define "cc-runtime-cluster.imageHash" -}}
{{- .image | sha256sum | trunc 8 -}}
{{- end -}}
