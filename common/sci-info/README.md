# sci-info

This chart deploys a ConfigMap with the release's sci labels and annotations. `sci-label-injector`
copies them onto the release's objects and their pod templates.

This chart **should not** be deployed stand-alone, it is meant to be used as a dependency
by other charts.

**Caveat:** Only use `sci-info` for the top-level chart (i.e. the chart that you're
deploying). If you use it for any dependencies of your top-level chart then you will get
multiple ConfigMaps with name clash.

## Usage

Add `sci-info` as a dependency to your chart's `Chart.yaml` file:

```yaml
dependencies:
  - name: sci-info
    repository: oci://keppel.eu-de-1.cloud.sap/ccloud-helm
    version: # use sci-info's current version from Chart.yaml
```

Run `helm dep up` to regenerate your chart's `Chart.lock` file.

The deploy pipeline supplies the values from a values file at deploy time, so you do not hand-edit
them into `values.yaml`:

```yaml
sci-info:
  labels:
    cloud.sap/sci-product: sci-example
    cloud.sap/sci-release-id: <40 hex>
    cloud.sap/sci-version: "1.2.3"
    cloud.sap/sci-build: "7"
  annotations:
    cloud.sap/sci-release-id: <64 hex>
    cloud.sap/sci-version: "1.2.3+7"
```

| Parameter | Required? | Description |
| --------- | --------- | ----------- |
| `labels` | no | Map of label keys to values. `sci-label-injector` copies them verbatim, so every value must be label-safe. When empty the chart renders no ConfigMap and the release is not opted in (the release still installs). |
| `annotations` | no | Map of annotation keys to values, for values that are not label-safe (the full release id, the full `+BUILD` version). |

When `labels` is set the chart renders two ConfigMaps: `sci-info-of-<release>` (a regular release member)
and `early-sci-info-of-<release>` (a `pre-install,pre-upgrade` hook copy that covers the window before
the regular ConfigMap is live). Both carry `data.labels` and `data.annotations`, each a JSON object
string, because a ConfigMap data key cannot hold a `cloud.sap/...` key. The injector prefers
`sci-info-of-<release>` and reads the `early-` copy only when the regular one is absent.

## Opting out

Helm does not delete the `early-` copy, because it is a hook and not a release member. To opt out,
deploy without `labels` (or without the dependency), then delete the copy by hand. Until then the
injector keeps stamping its labels:

```sh
kubectl -n <namespace> delete configmap early-sci-info-of-<release>
```

Do the same after `helm uninstall`.
