# Metal Settings Helm Chart

This Helm chart deploys BIOS/BMC firmware versions and settings for bare-metal servers managed by metal-operator / metal-maintenance-operator.

## Overview

Every vendor/model is configured through two separate, single-purpose places in `values.yaml`:

1. **`parameters:`** — USER INPUT. Per vendor/model firmware/settings data (version, imagePath/imageURI, settingsFileName/settingsContent) and `enabled` toggles. It has no `rollouts` key: all routing lives in `rollouts.types`. The only place that changes when bumping a firmware version, a settings file, or turning a vendor/model/domain/variant on or off.
2. **`workflow:` / `rollouts.types:`** — WORKFLOW. `workflow:` is the static, vendor/model-agnostic definition of the 6-step chain shape (stepName/kind, in order). `rollouts.types:` maps every known cluster type to a LIST OF RULES (each optionally filtered by model/kind/server) that select which `workflow` applies — see [rollouts.types](#rolloutstypes--workflowserver-selection-keyed-by-cluster-type) below.

`_helpers.tpl`'s `metal-settings.computedChain` combines both (plus the `crdVersionControl.features.readinessGates.enabled` feature flag) into the final ordered chain for a given model + cluster type, which the 5 step templates (`bios_settings`, `bios_versions`, `bmc_settings`, `bmc_versions`, `firmware_updates`) render into Kubernetes custom resources. A sixth template, `server_readiness_rules`, reuses the same chain to render the readiness rules:

| Kind | Rendered | Purpose |
|------|----------|---------|
| `BMCSettingsSet`  | once per effective cluster type | BMC manager settings (disabled by default) |
| `BMCVersionSet`   | once per model | Target BMC firmware version |
| `BIOSVersionSet`  | once per model | Target BIOS firmware version |
| `BIOSSettingsSet` | once per effective cluster type | BIOS configuration settings |
| `FirmwareUpdateSet` | once per effective cluster type | Dell repository-based firmware update (disabled by default) |
| `ServerReadinessRule` | once per model and effective cluster type | Keeps new Servers tainted until the chain has finished (disabled by default, requires `readinessGates`) — see [Server Readiness Rules](#server-readiness-rules-featuresserverreadiness) |

Additionally, when `bmcSettings.enabled` is true and the corresponding name is set, the chart creates:
- A `ConfigMap` (`clusterConfig.configMapName`) holding cluster-level values (e.g. syslog server). It carries the label `metal.ironcore.dev/bmcsettings-variable-source: "true"`, which marks it as a variable source for `BMCSettings` `configMapKeyRef` variables.
- A `Secret` (`clusterConfig.hpeLicenseSecretName`) holding the HPE iLO license key.

```mermaid
flowchart LR
    subgraph input["values.yaml and cluster override"]
        P["parameters:<br/>defines data for vendor, model, domain<br/>versions, settings, enabled/disabled"]
        W["workflow:<br/> defines 6 ordered steps<br/>declares kind, versionKey, settingsKey"]
        R["rollouts.types<br/>selects cluster type as needed<br/>defines filter and workflow for control"]
        F["crdVersionControl<br/>defines apiVersions for CRD, features to enable,<br/>eg:readinessGates"]
        CC["clusterConfig<br/>defines additional datas: configMapName, syslogServer,<br/>HPE license"]
    end

    subgraph files["Chart files"]
        BIOSF["bios_settings/*.yaml"]
        BMCF["bmc_settings/*.yaml"]
    end

    CH["_helpers.tpl<br/>metal-settings.computedChain<br/>per model and cluster type"]

    subgraph out["Rendered resources"]
        BMCS["BMCSettingsSet<br/>per cluster type defined by rollouts"]
        BMCV["BMCVersionSet<br/>per model type defined by parameters"]
        BIOSV["BIOSVersionSet<br/>per model type defined by parameters"]
        BIOSS["BIOSSettingsSet<br/>per cluster type defined by rollouts"]
        FW["FirmwareUpdateSet<br/>per cluster type defined by rollouts"]
        SRR["ServerReadinessRule<br/>per model and cluster type, when serverReadiness enabled"]
        CM["ConfigMap and Secret<br/>cluster-level values, when BMCSettings enabled in crdVersionControl"]
    end

    W -->|"referenced by"| R
    R -->|"which workflow, cluster type, filters (model, servers)"| CH
    P -->|"leaf data"| CH
    F -->|"feature filters, apiVersions"| CH
    BIOSF --> BIOSS
    BMCF --> BMCS
    CH --> BMCS
    CH --> BMCV
    CH --> BIOSV
    CH --> BIOSS
    CH --> FW
    CH --> SRR
    CC -->|"values are used to create resources"| CM
    CC -->|"referenced in spec of CRD"| BMCS
```

Settings content is stored as flat YAML files under `bios_settings/` and `bmc_settings/`, referenced by filename via `settingsFileName` (or inlined via `settingsContent`). See [Parameters](#parameters-parameters--user-input), [Workflow](#workflow--the-static-workflow-shape), and [rollouts.types](#rolloutstypes--workflowserver-selection-keyed-by-cluster-type) below for the full schema, [crdVersionControl](#crdversioncontrol) for per-kind toggles and ordered/gated rollouts, and [setMetadataName](#setmetadataname-custom--dynamic-resource-names) for custom/dynamic resource naming.

## How the Resources Are Generated

Two stages run for every model and cluster type: each step template drives the render and calls `computedChain`, which decides which steps the model gets and how they are wired together. The `server_readiness_rules` template calls `computedChain` the same way, but renders no step: it derives the rule conditions from the chain (see [Server Readiness Rules](#server-readiness-rules-featuresserverreadiness)).

### 1. Rendering each step (step templates)

All five step templates (`bios_settings`, `bios_versions`, `bmc_settings`, `bmc_versions`, `firmware_updates`) follow this path; each renders only its own kind:

```mermaid
flowchart TD
    START["helm template runs a step template"] --> T{"features.kind.enabled?"}
    T -->|"false"| NONE["Nothing rendered"]
    T -->|"true"| L{"legacy top-level machines key set?"}
    L -->|"yes"| F1["FAIL: machines is no longer supported"]
    L -->|"no"| G{"readinessGates.enabled?"}
    G -->|"true"| API{"any apiVersion still on<br/>metal.ironcore.dev group?"}
    API -->|"yes"| F2["FAIL: gates need maintenance-operator groups"]
    API -->|"no"| LOOP
    G -->|"false"| LOOP
    LOOP["For each vendor and model in parameters<br/>reserved keys enabled, if false rollouts are skipped"] --> CT["For each effective cluster type"]
    CT --> CC["computedChain (see below flowchart) returns the steps of every matched rule"]
    CC --> SORT["Steps re-sorted by explicit order"]
    SORT --> K{"Step kind?"}
    K -->|"unknown kind"| F3["FAIL: unknown kind"]
    K -->|"another template's CR kind"| SKIP["Rendered by that template"]
    K -->|"this template's CR kind"| REQ{"Required data present? see below which fields/data are required/computed"}
    REQ -->|"no"| F4["FAIL: missing required field"]
    REQ -->|"yes"| EN{"Step enabled?<br/>bool or tpl string, default true"}
    EN -->|"false"| OFF["Not rendered"]
    EN -->|"true"| GC{"readinessGates.enabled?"}
    GC -->|"true"| GR["Require completionConditionType<br/>and readinessGates on non-first steps"]
    GC -->|"false"| NAME
    GR --> NAME["Resolve metadata.name, see setMetadataName section"]
    NAME --> BUILD["Build selector, template fields,<br/>serverMaintenancePolicy, retryPolicy"]
    BUILD --> OUT["Rendered resource"]

    VK["Version kinds: collected across every cluster type and rule<br/>FAIL if they differ, rendered once per model"] -.-> REQ
```

### 2. Resolving the chain (`computedChain`)

What `computedChain` does for one model at one cluster type, before the template renders anything:

```mermaid
flowchart TD
    IN["computedChain: vendor, model, clusterType"] --> EN{"vendor.enabled and model.enabled?"}
    EN -->|"false"| EMPTY["Empty result"]
    EN -->|"true"| M["Match rollouts.types rules, see rollouts flowchart"]
    M -->|"no rule matches"| F1["FAIL: no workflow resolves"]
    M --> R["For each matched rule, keyed by ruleIndex"]
    R --> WF["Workflow may be a tpl string: rendered and parsed"]
    WF --> VAL["Validate step keys: lowerCamelCase,<br/>order present and unique"]
    VAL --> STEP["Walk steps in order"]
    STEP --> DK["Domain is the first segment of settingsKey, versionKey or paramsKey<br/>exactly one per step, format domain.kind.key"]
    DK -->|"bad format or wrong domain"| F2["FAIL"]
    DK --> DATA["Read parameters.vendor.model.domain"]
    DATA --> HAS{"Data present?<br/>domain, variant and key enabled, key exists"}
    HAS -->|"no"| OMIT["Step omitted"]
    HAS -->|"yes"| SUP{"Suppressed by the rule?<br/>include.resources, or exclude without servers"}
    SUP -->|"yes"| OMIT
    SUP -->|"no"| BUILD["Build params<br/>settings: settingsFileName, settingsContent<br/>versions: version, imagePath, imageURI<br/>params: object passed through minus reserved keys<br/>serverFilter from the rule's include and exclude servers<br/>setMetadataName from the step"]
    BUILD --> GT{"readinessGates.enabled?"}
    GT -->|"true"| GATES["completionConditionType: override or<br/>metal.cloud.sap/stepN-name-done<br/>readinessGates: override, else the previous rendered step<br/>first step has none"]
    GT -->|"false"| ADD
    GATES --> ADD["Add step to the rule result<br/>previous condition advances"]
    ADD --> DUP{"Two step keys normalize to the same name?"}
    DUP -->|"yes"| F3["FAIL"]
    DUP -->|"no"| NEXT["Next step"]
    OMIT --> NEXT
```

An omitted step does not advance the previous condition, so the next rendered step gates on the nearest earlier step that was rendered.

## From `values.yaml` to Rendered Resource

One real, complete worked example — Dell PowerEdge R7615, `cc-kvm-compute` cluster type, default (non-gated) rendering — showing exactly where every field in each kind of rendered Custom Resource comes from.

Every input and the field it ends up in on a rendered resource:

```mermaid
flowchart LR
    subgraph in["Inputs in values.yaml"]
        AVI["crdVersionControl.apiVersions.kind"]
        FT["crdVersionControl.features.kind<br/>enabled, serverMaintenancePolicy, retryPolicy"]
        RG["features.readinessGates.enabled"]
        LK["labelKeys<br/>type, clusterType, serverName"]
        FR["firmwareRepo: scheme, host, hostOverride<br/>global: region, tld"]
        PV["parameters versions<br/>version, imagePath, imageURI"]
        PS["parameters settings<br/>settingsFileName, settingsContent"]
        PF["parameters firmware params<br/>shareName, catalogFile, rebootNeeded, ..."]
        RT["rollouts.types rule<br/>include.servers, exclude.servers"]
        WS["workflow step<br/>setMetadataName and overrides"]
        CC["clusterConfig<br/>managedNamespace, configMapName,<br/>syslogServer, hpeLicenseSecretName, hpeLicenseKey"]
        FNS["features.firmware.namespace"]
    end

    subgraph spec["Fields on a rendered resource"]
        APIV["apiVersion"]
        NAME["metadata.name"]
        NS["metadata.namespace<br/>FirmwareUpdateSet only"]
        SEL["selector.matchLabels"]
        ME["selector.matchExpressions<br/>In or NotIn on the server name label"]
        MP["template.serverMaintenancePolicy"]
        RP["template.retryPolicy<br/>only when set"]
        VER["template.version"]
        IMG["template.image.URI<br/>and transferProtocol"]
        SET["settings content"]
        DR["template.dellRepository<br/>and passthrough fields"]
        GATES["template.completionConditionType<br/>and readinessGates"]
    end

    subgraph aux["Auxiliary objects"]
        CM["ConfigMap<br/>needs bmcSettings.enabled and configMapName"]
        SEC["Secret<br/>needs bmcSettings.enabled and hpeLicenseSecretName"]
    end

    AVI --> APIV
    FT --> MP
    FT --> RP
    RG --> GATES
    RG -->|"adds step name suffix to generated names"| NAME
    WS -->|"setMetadataName"| NAME
    WS -->|"override fields"| GATES
    LK --> SEL
    LK -->|"serverName key"| ME
    RT --> ME
    PV --> VER
    PV --> IMG
    FR --> IMG
    FR -->|"address, shareType defaults"| DR
    PS --> SET
    PF --> DR
    FNS --> NS
    CC --> CM
    CC --> SEC
```

How each CR's spec data is resolved. Every step reads its data from `parameters.<vendor>.<model>.<domain>`, at the path given by the step's `settingsKey`, `versionKey` or `paramsKey`:

```mermaid
flowchart TD
    subgraph SETK["BIOSSettingsSet and BMCSettingsSet"]
        S0["parameters.vendor.model.#lt;bios or bmc#gt;.settings.#lt;key#gt;"]
        S0 --> S1{"Entry is a plain string or an object?"}
        S1 -->|"string"| S2["settingsFileName = the string"]
        S1 -->|"object"| S3["settingsFileName and or settingsContent<br/>plus optional enabled"]
        S2 --> S4{"settingsContent set?"}
        S3 --> S4
        S4 -->|"yes"| S5["Inline content used as is<br/>wins over settingsFileName"]
        S4 -->|"no"| S6{"Kind?"}
        S6 -->|"BIOS"| S7["bios_settings file inlined verbatim"]
        S6 -->|"BMC"| S8["bmc_settings file rendered with tpl<br/>so clusterConfig values can be used"]
        S0 -->|"if the workflow step has a versionKey"| SV2["reads and sets the version field of that versions entry"]
        S0 -->|"neither file nor content"| SX["FAIL"]
    end

    subgraph VERK["BIOSVersionSet and BMCVersionSet"]
        V0["parameters.vendor.model.#lt;bios or bmc#gt;.versions.#lt;key#gt;<br/>fields: version, imagePath, imageURI"]
        V0 --> VV["template.version = version<br/>FAIL when missing"]
        V0 --> V1{"imageURI set?"}
        V1 -->|"yes"| V2["image.URI = imageURI"]
        V1 -->|"no"| V3{"firmwareRepo.hostOverride set?"}
        V3 -->|"yes"| V4["host = hostOverride"]
        V3 -->|"no"| V5["host = host.region.tld"]
        V4 --> V6["image.URI = scheme://host + imagePath<br/>FAIL when imagePath is missing too"]
        V5 --> V6
        V2 --> V7["transferProtocol = upper-cased firmwareRepo.scheme"]
        V6 --> V7
    end

    subgraph FWK["FirmwareUpdateSet"]
        F0["parameters.vendor.model.firmware.params.#lt;key#gt;"]
        F0 --> F1["Whole object taken as is<br/>except enabled and the override keys"]
        F1 --> F2["Dell repository fields packed into dellRepository<br/>shareName, catalogFile, shareType, address, rebootNeeded, ...<br/>flat, or already nested under dellRepository"]
        F1 --> F5["Every other field passed through to the CR spec<br/>e.g. progressDeadlineSeconds"]
        F2 --> F6{"Any Dell repository field?"}
        F6 -->|"no"| FX["FAIL"]
        F6 -->|"yes"| F7{"address and shareType set per model?"}
        F7 -->|"no"| F8["address from firmwareRepo host<br/>shareType = upper-cased scheme"]
        F7 -->|"yes"| F9["Per-model values kept"]
        F10["serverMaintenancePolicy and retryPolicy<br/>always from crdVersionControl.features.firmware"]
    end
```

`Workflow:` + `rollouts.types:` decide the SHAPE of each step (`order`/`kind`/`versionKey`/`settingsKey`) and which cluster type(s) get a resource at all - `parameters:` only ever supplies the leaf data a step's `versionKey`/`settingsKey`/`paramsKey` points at. `poweredge-r7615` doesn't override either, so it resolves to the chart's single default rule for every cluster type (see [Workflow](#workflow--the-static-workflow-shape) / [rollouts.types](#rolloutstypes--workflowserver-selection-keyed-by-cluster-type) above):

```yaml
defaultRollouts:
  types:
    cc-kvm-compute:
      - workflow: *workflow   # one rule, no filter -> matches every model, including poweredge-r7615

workflow: &workflow
  bmcSettingsInitial:
    order: 1
    kind: BMCSettingsSet
    settingsKey: bmc.settings.initialSettings
    enabled: "{{ .Values.crdVersionControl.features.readinessGates.enabled }}"
    # crdVersionControl.features.readinessGates.enabled defaults to false -> this step's "enabled"
    # resolves to false -> no BMCSettingsSet is rendered for bmc-settings-initial at all (see
    # metal-settings.stepEnabled in _helpers.tpl). Set that flag true to turn this step on instead.
  bmcVersion:
    order: 2
    kind: BMCVersionSet
    versionKey: bmc.versions.defaultVersion   # -> reads parameters.dell.poweredge-r7615.bmc.versions.defaultVersion
  biosVersion:
    order: 3
    kind: BIOSVersionSet
    versionKey: bios.versions.defaultVersion   # -> reads parameters.dell.poweredge-r7615.bios.versions.defaultVersion
  biosSettings:
    order: 5
    kind: BIOSSettingsSet
    versionKey: bios.versions.defaultVersion
    settingsKey: bios.settings.defaultSettings  # -> reads parameters.dell.poweredge-r7615.bios.settings.defaultSettings
    # Optional per-step overrides (none set here, so every rendered resource below uses the
    # auto-computed defaults): setMetadataName (custom name), completionConditionTypeOverride /
    # readinessGatesOverride (only meaningful once crdVersionControl.features.readinessGates.enabled
    # is true - see "Readiness-Gate Chaining" below).
  firmware:
    order: 6
    kind: FirmwareUpdateSet
    paramsKey: firmware.params.defaultVersion   # -> reads parameters.dell.poweredge-r7615.firmware.params.defaultVersion, verbatim
```

Input (`values.yaml`, trimmed to what this example needs):

```yaml
labelKeys:
  type: "kubernetes.metal.cloud.sap/type"
  clusterType: "kubernetes.metal.cloud.sap/cluster-type"
firmwareRepo:
  scheme: https
  host: repo
global:
  region: eu-de-1
  tld: cloud.sap
crdVersionControl:
  apiVersions:
    biosSettingsSet: metal.ironcore.dev/v1alpha1
    bmcSettingsSet: metal.ironcore.dev/v1alpha1
    biosVersionSet: metal.ironcore.dev/v1alpha1
    bmcVersionSet: metal.ironcore.dev/v1alpha1
    firmwareUpdateSet: system.metal.ironcore.dev/v1alpha1

parameters:
  dell:
    poweredge-r7615:
      bmc:
        versions:
          defaultVersion:
            version: "7.20.60.50"
            imagePath: "/hw-firmware/dell/poweredge-r7615/iDRAC-with-Lifecycle-Controller_Firmware_6CKFT_WN64_7.20.60.50_A00.EXE"
        settings:
          defaultSettings: dell-default.yaml
      bios:
        versions:
          defaultVersion:
            version: "1.11.2"
            imagePath: "/hw-firmware/dell/poweredge-r7615/BIOS_5MVJG_WN64_1.11.2.EXE"
        settings:
          defaultSettings: dell-r7615.yaml
      firmware:
        params:
          defaultVersion:
            shareName: "/hw-firmware/dell/dell_vpod_fw_repository/firmware_80u3_04_2026"
            catalogFile: "Driver_and_Firmware_20_04_2026_Converged_Cloud_wo_BIOS_idrac_Catalog.xml"
            certificateVerification: Ignore
            rebootNeeded: true
            progressDeadlineSeconds: 3600
```

### → `BIOSSettingsSet`

```yaml
apiVersion: metal.ironcore.dev/v1alpha1        # crdVersionControl.apiVersions.biosSettingsSet
kind: BIOSSettingsSet
metadata:
  name: dell-poweredge-r7615-cc-kvm-compute    # auto-computed: "<vendor>-<model>-<clusterType>" (lower-cased)
                                                # - no setMetadataName set on the bios-settings Workflow step, so this is the default
spec:
  serverSelector:
    matchLabels:
      kubernetes.metal.cloud.sap/type: poweredge-r7615          # labelKeys.type: <model> (the parameters.dell.<model> map key)
      kubernetes.metal.cloud.sap/cluster-type: cc-kvm-compute   # labelKeys.clusterType: <clusterType> currently being rendered
    # No matchExpressions block: no matching rollouts.types rule set an include.servers/
    # exclude.servers -> targets every server matching the labels above. If the matched rule DID
    # set e.g. filter.include.servers: [node003-bb086], this would instead render:
    #   matchExpressions:
    #     - key: kubernetes.metal.cloud.sap/name
    #       operator: In
    #       values: ["node003-bb086"]
    # (operator: NotIn when the servers came from "exclude" instead of "include" - see
    # metal-settings.serverMatchExpressions in _helpers.tpl).
  biosSettingsTemplate:
    serverMaintenancePolicy: OwnerApproval       # crdVersionControl.features.biosSettings.serverMaintenancePolicy
    retryPolicy:
      maxAttempts: 5                             # crdVersionControl.features.biosSettings.retryPolicy
    settingsFlow:                                 # content of bios_settings/dell-r7615.yaml (parameters.dell.poweredge-r7615.bios.settings.defaultSettings),
    - name: enableIntegratedNIC                   # loaded via $.Files.Get and inlined verbatim (not rendered via tpl, unlike BMC settings below)
      priority: 10
      settings:
        EmbNic1Nic2: Enabled
    # ...rest of bios_settings/dell-r7615.yaml's settingsFlow entries...
    version: "1.11.2"                             # parameters.dell.poweredge-r7615.bios.versions.defaultVersion.version
```

### → `BIOSVersionSet` (rendered once per model, not per cluster type)

```yaml
apiVersion: metal.ironcore.dev/v1alpha1        # crdVersionControl.apiVersions.biosVersionSet
kind: BIOSVersionSet
metadata:
  name: dell-poweredge-r7615                    # auto-computed: "<vendor>-<model>" - no clusterType suffix (Version-kind steps render once per model)
                                                 # - a setMetadataName on the bios-version step would replace this outright, used verbatim (no suffix)
spec:
  serverSelector:
    matchLabels:
      kubernetes.metal.cloud.sap/type: poweredge-r7615   # labelKeys.type: <model> - no clusterType label (applies regardless of cluster type)
  biosVersionTemplate:
    serverMaintenancePolicy: OwnerApproval       # crdVersionControl.features.biosVersions.serverMaintenancePolicy
    version: "1.11.2"                            # parameters.dell.poweredge-r7615.bios.versions.defaultVersion.version
    image:
      # firmwareRepo.scheme + "://" + firmwareRepo.host + "." + global.region + "." + global.tld + imagePath
      # Overrides available: firmwareRepo.hostOverride replaces "firmwareRepo.host + region + tld" outright for
      # every model; versions.defaultVersion.imageURI (legacy) replaces this whole composed URI for just this
      # one version variant instead of imagePath (see "Firmware Repository" below).
      URI: "https://repo.eu-de-1.cloud.sap/hw-firmware/dell/poweredge-r7615/BIOS_5MVJG_WN64_1.11.2.EXE"
      transferProtocol: "HTTPS"                  # upper(firmwareRepo.scheme) - follows the same host/scheme config as the URI above.
    retryPolicy:
      maxAttempts: 5                             # crdVersionControl.features.biosVersions.retryPolicy
```

### → `BMCVersionSet` (rendered once per model, mirrors `BIOSVersionSet`)

```yaml
apiVersion: metal.ironcore.dev/v1alpha1        # crdVersionControl.apiVersions.bmcVersionSet
kind: BMCVersionSet
metadata:
  name: dell-poweredge-r7615
spec:
  bmcSelector:
    matchLabels:
      kubernetes.metal.cloud.sap/type: poweredge-r7615
  bmcVersionTemplate:
    serverMaintenancePolicy: OwnerApproval       # crdVersionControl.features.bmcVersions.serverMaintenancePolicy
    version: "7.20.60.50"                       # parameters.dell.poweredge-r7615.bmc.versions.defaultVersion.version
    image:
      # Same composition + override rules as BIOSVersionSet above (firmwareRepo.hostOverride / versions.<key>.imageURI)
      URI: "https://repo.eu-de-1.cloud.sap/hw-firmware/dell/poweredge-r7615/iDRAC-with-Lifecycle-Controller_Firmware_6CKFT_WN64_7.20.60.50_A00.EXE"
      transferProtocol: "HTTPS"                  # upper(firmwareRepo.scheme), same as BIOSVersionSet above
    retryPolicy:
      maxAttempts: 5                             # crdVersionControl.features.bmcVersions.retryPolicy
```

### → `BMCSettingsSet` (disabled by default — requires `clusterConfig` + `crdVersionControl.features.bmcSettings.enabled: true`)

```yaml
crdVersionControl:
  features:
    bmcSettings:
      enabled: false   # the chart's actual default - with this (unchanged), bmc_settings.yaml's top-level
                       # {{- if .Values.crdVersionControl.features.bmcSettings.enabled }} is false, so NO
                       # BMCSettingsSet is rendered for ANY model/cluster type - not even an empty list, the
                       # whole template produces no output. Set true (and clusterConfig.configMapName/
                       # syslogServer) to render the resource shown below.
```

```yaml
apiVersion: metal.ironcore.dev/v1alpha1
kind: BMCSettingsSet
metadata:
  name: dell-poweredge-r7615-cc-kvm-compute
spec:
  bmcSelector:
    matchLabels:
      kubernetes.metal.cloud.sap/type: poweredge-r7615
      kubernetes.metal.cloud.sap/cluster-type: cc-kvm-compute
    # Same serverFilter -> matchExpressions behavior as BIOSSettingsSet above.
  bmcSettingsTemplate:
    serverMaintenancePolicy: OwnerApproval       # crdVersionControl.features.bmcSettings.serverMaintenancePolicy
    version: "7.20.60.50"                       # parameters.dell.poweredge-r7615.bmc.versions.defaultVersion.version
    # Content of bmc_settings/dell-default.yaml (parameters.dell.poweredge-r7615.bmc.settings.defaultSettings), loaded via
    # $.Files.Get and rendered via `tpl` (unlike BIOS settings) - so it can reference clusterConfig.* Helm values directly:
    settingsFlow:
    - name: defaultSettings
      priority: 10
      settings:
        IPMILan.1.Enable: "Enabled"
        SysLog.1.Server1: "$(SyslogServer)"       # literal $(...) left for the operator to resolve at reconcile time (see "variables" below) - not Helm templating
        # ...rest of bmc_settings/dell-default.yaml's settings...
    variables:
      # Every "variables" entry below is static template content from bmc_settings/dell-default.yaml - resolved by the
      # operator at reconcile time (objectFieldRef/configMapKeyRef), not by this chart.
      - key: SyslogServer
        valueFrom:
          configMapKeyRef:
            name: metal-bmc-settings              # clusterConfig.configMapName
            namespace: metal-servers              # clusterConfig.managedNamespace
            key: syslogServer                     # ConfigMap's own data.syslogServer == clusterConfig.syslogServer (see bmc-settings-configmap.yaml)
      # ...NodeName/BB/Region variables (objectFieldRef against BMC labels) - see bmc_settings/dell-default.yaml...
```

### → `FirmwareUpdateSet` (disabled by default — requires `crdVersionControl.features.firmware.enabled: true`)

```yaml
apiVersion: system.metal.ironcore.dev/v1alpha1  # crdVersionControl.apiVersions.firmwareUpdateSet
kind: FirmwareUpdateSet
metadata:
  name: dell-poweredge-r7615-cc-kvm-compute
  namespace: metal-servers                       # crdVersionControl.features.firmware.namespace
spec:
  serverSelector:
    matchLabels:
      kubernetes.metal.cloud.sap/type: poweredge-r7615
      kubernetes.metal.cloud.sap/cluster-type: cc-kvm-compute
    # Same serverFilter -> matchExpressions behavior as BIOSSettingsSet above.
  firmwareUpdateTemplate:
    dellRepository:
      # address/shareType default from firmwareRepo (host+region+tld / upper(scheme)), same composition as
      # BIOSVersionSet/BMCVersionSet's image.URI above - OR set firmware.params.<key>.address/.shareType
      # directly to override these two fields for just this one model's firmware step, independent of imagePath's
      # imageURI-style override (see the "generic escape hatch" note on firmware.params.<key> in values.yaml).
      address: repo.eu-de-1.cloud.sap             # firmwareRepo.host + "." + global.region + "." + global.tld (default, since not set per-model)
      shareType: HTTPS                            # upper(firmwareRepo.scheme) (default, since not set per-model)
      shareName: /hw-firmware/dell/dell_vpod_fw_repository/firmware_80u3_04_2026   # parameters.dell.poweredge-r7615.firmware.params.defaultVersion.shareName
      catalogFile: Driver_and_Firmware_20_04_2026_Converged_Cloud_wo_BIOS_idrac_Catalog.xml  # ...params.defaultVersion.catalogFile
      certificateVerification: Ignore             # ...params.defaultVersion.certificateVerification
      rebootNeeded: true                          # ...params.defaultVersion.rebootNeeded
    progressDeadlineSeconds: 3600                  # ...params.defaultVersion.progressDeadlineSeconds (passed through verbatim - see firmware.params.<key>'s "generic escape hatch" in values.yaml)
    retryPolicy:
      maxAttempts: 5                               # crdVersionControl.features.firmware.retryPolicy
    serverMaintenancePolicy: OwnerApproval         # crdVersionControl.features.firmware.serverMaintenancePolicy
```

## Cluster-Type Scoping and enabled Toggles

- **`rollouts.types:`** (top-level, optional) — the REAL cluster type(s) present on the cluster this release is deployed to, set via the cluster's own kube-secrets/foundation-deployment values override. — this lets user restrict deployment to a SUBSET of the chart's known cluster types. If left unset (the default), it falls back to `defaultRollouts.types` (the full catalog). See [rollouts.types](#rolloutstypes--workflowserver-selection-keyed-by-cluster-type) below for the full rule-list schema.
- **`enabled` toggles** cascade top-down through five independent, optional levels (all default `true` when unset — a disabled level skips every step under it regardless of its children's own `enabled` values): 
  - `parameters.<vendor>.enabled` (vendor), 
  - `parameters.<vendor>.<model>.enabled` (model), 
  - `parameters.<vendor>.<model>.<bmc|bios>.enabled` (domain), 
  - `parameters.<vendor>.<model>.<bmc|bios>.versions.<key>.enabled`, and `...settings.<key>.enabled` (one specific firmware/settings variant). 

See [Parameters](#parameters-parameters--user-input) below for a worked example at every level.

This enables testing a vendor/model in one region before a global rollout, gradual rollouts, disabling a not-yet-ready settings variant.

## Values

### Cluster Configuration (`clusterConfig`)

Cluster-level values shared across templates. These are region/deployment-specific and must be overridden per environment:

```yaml
clusterConfig:
  configMapName: ""             # Name of the ConfigMap created by this chart.
                                # Referenced by Dell BMCSettings variables (syslogServer).
                                # Required when bmcSettings.enabled=true and Dell models are used.
  syslogServer: ""              # Dell iDRAC syslog endpoint, e.g. "remotesyslog.cc.qa-de-1.cloud.sap"
  hpeLicenseSecretName: ""      # Name of the Secret created by this chart for the HPE iLO license.
                                # Required when bmcSettings.enabled=true and HPE models are used.
  hpeLicenseKey: ""             # HPE iLO license key value stored in the Secret above.
                                # In production, inject via Vault / SealedSecrets instead of plain values.
  managedNamespace: "metal-servers"   # Namespace where the ConfigMap/Secret above are deployed
```

## crdVersionControl

One top-level values key controlling both per-kind enable/retryPolicy toggles and optional ordered/gated rollout chaining.

### Per-kind enable toggles

```yaml
crdVersionControl:
  features:
    biosSettings:
      enabled: true                    # Enable/disable all BIOSSettingsSet resources
      serverMaintenancePolicy: OwnerApproval   # -> biosSettingsTemplate.serverMaintenancePolicy
      retryPolicy:
        maxAttempts: 5

    bmcSettings:
      enabled: false                   # Disabled by default - see below
      serverMaintenancePolicy: OwnerApproval   # -> bmcSettingsTemplate.serverMaintenancePolicy

    biosVersions:
      enabled: true
      serverMaintenancePolicy: OwnerApproval   # -> biosVersionTemplate.serverMaintenancePolicy
      # updatePolicy: Force            # -> biosVersionTemplate.updatePolicy. Optional, rendered only when set. Only "Force" is supported
      retryPolicy:
        maxAttempts: 5

    bmcVersions:
      enabled: true
      serverMaintenancePolicy: OwnerApproval   # -> bmcVersionTemplate.serverMaintenancePolicy
      # updatePolicy: Force            # -> bmcVersionTemplate.updatePolicy. Optional, rendered only when set. Only "Force" is supported
      retryPolicy:
        maxAttempts: 5

    firmware:
      enabled: false                   # Disabled by default - Dell repository-based updates only
      namespace: "metal-servers"       # -> FirmwareUpdateSet metadata.namespace (independent of clusterConfig.managedNamespace)
      serverMaintenancePolicy: OwnerApproval   # -> firmwareUpdateTemplate.serverMaintenancePolicy (always wins, same as every other kind)
      retryPolicy:
        maxAttempts: 5
```

`serverMaintenancePolicy` (`OwnerApproval` by default, for every kind) is passed straight through to each kind's own `<kind>Template.serverMaintenancePolicy` field - override per-kind to change who/what must approve maintenance on affected Servers.

All vendor/model entries are defined under `parameters:` in `values.yaml` (see below) — there's no separate filter configuration anymore; use `rollouts.types` and `enabled` toggles instead.

### BMCSettingsSet specifics

BMC settings are **disabled by default** and require `clusterConfig` values to be set for each region.

When enabled, one `BMCSettingsSet` is generated per `bmc-settings` chain step (once per effective cluster type). Settings content is loaded from `bmc_settings/<settingsFileName>` and rendered via `tpl`, allowing `{{ .Values.clusterConfig.* }}` references inside the files.

Dynamic per-BMC values (hostname, region, building-block) are resolved at reconcile time via `objectFieldRef` — they are **not** Helm values and require no chart configuration.

With `features.readinessGates.enabled: true`, a first `bmc-settings-initial` step (reading `bmc.settings.initialSettings`) is also rendered as a `BMCSettingsSet` before the BMC firmware update. Initial settings can differ per hardware generation, so each model points `initialSettings` at the settings file that fits it.

```mermaid
flowchart LR
    subgraph helm["Helm render time"]
        GATE["crdVersionControl.features.bmcSettings.enabled"]
        F["bmc_settings/dell-default.yaml<br/>settings and variables"]
        V["values.yaml<br/>clusterConfig.syslogServer"]
    end

    subgraph k8s["Kubernetes objects"]
        SS["BMCSettingsSet"]
        CM["ConfigMap metal-bmc-settings<br/>data.syslogServer"]
        BS["BMCSettings<br/>one per matched BMC"]
        BMCO["BMC labels<br/>NodeName, BB, Region"]
    end

    subgraph op["Operator at reconcile time"]
        RV["Resolve variables"]
        AV["Substitute $(...) in settings"]
        AP["Apply settings to the BMC"]
    end

    GATE -->|"true: render, false: nothing"| SS
    F -->|"bmcSettingsTemplate"| SS
    V -->|"tpl in settings file"| SS
    V --> CM
    SS -->|"bmcSelector"| BS
    BS -->|"spec.variables"| RV
    CM -->|"configMapKeyRef key syslogServer<br/>to variable SyslogServer"| RV
    BMCO -->|"objectFieldRef"| RV
    RV --> AV --> AP
```

#### Enabling BMCSettings for Dell

```yaml
crdVersionControl:
  features:
    bmcSettings:
      enabled: true

clusterConfig:
  configMapName: metal-bmc-settings
  syslogServer: "remotesyslog.cc.qa-de-1.cloud.sap"
```

#### Enabling BMCSettings for HPE (with license key)

```yaml
crdVersionControl:
  features:
    bmcSettings:
      enabled: true

clusterConfig:
  hpeLicenseSecretName: hpe-ilo-license
  hpeLicenseKey: "XXXXX-XXXXX-XXXXX-XXXXX-XXXXX"  # or inject via Vault
```

### Readiness-Gate Chaining (apiVersions / readinessGates)

```yaml
crdVersionControl:
  apiVersions:
    biosSettingsSet: "metal.ironcore.dev/v1alpha1"
    bmcSettingsSet: "metal.ironcore.dev/v1alpha1"
    biosVersionSet: "metal.ironcore.dev/v1alpha1"
    bmcVersionSet: "metal.ironcore.dev/v1alpha1"
    firmwareUpdateSet: "system.metal.ironcore.dev/v1alpha1"
    serverReadinessRule: "metal.ironcore.dev/v1alpha1"
  features:
    readinessGates:
      enabled: false
```

- `apiVersions.*`: which CRD group/version to render the generated resources against. metal-operator (single-group) serves the four BIOS/BMC settings/version kinds under `metal.ironcore.dev/v1alpha1`. metal-maintenance-operator (multigroup) serves them under group-qualified versions: `system.metal.ironcore.dev/v1alpha1` for BIOS kinds, `baseboard.metal.ironcore.dev/v1alpha1` for BMC kinds. `FirmwareUpdateSet` is only served by metal-maintenance-operator's `system.metal.ironcore.dev/v1alpha1` group - there is no plain metal-operator equivalent. `ServerReadinessRule` is served by metal-operator under `metal.ironcore.dev/v1alpha1`; unlike the four kinds above it keeps that group even when `readinessGates` is enabled.
- `features.readinessGates.enabled` (default `false`) changes **how** a model's chain steps are rendered, not where their data comes from:
  - `false` (default): each chain step renders as an independent resource with no `readinessGates`/`completionConditionType` fields — compatible with the plain metal-operator apiVersions.
  - `true`: each model's chain steps render as an ORDERED sequence of resources. A step only starts once the previous step's `completionConditionType` has been patched (`status: True`) onto the related Server(s) — mirroring metal-maintenance-operator's e2e chain test. Every rendered step must then set `completionConditionType`, and every non-first step must set `readinessGates` (the chart computes both generically; it fails fast if either is missing).

**Precondition**: enabling `readinessGates` requires `crdVersionControl.apiVersions.*` to already point at metal-maintenance-operator's groups — the plain metal-operator group has no `readinessGates`/`completionConditionType` fields at all. The chart fails fast if this precondition isn't met.

What changes between disabled and enabled:

```mermaid
flowchart LR
    G{"features.readinessGates.enabled"}

    subgraph OFF["false (default)"]
        O1["Any apiVersions work, including metal.ironcore.dev"]
        O2["No completionConditionType, no readinessGates"]
        O3["Generated names have no step name suffix"]
        O4["bmc-settings-initial is not rendered<br/>its enabled follows this flag"]
        O5["Resources are independent of each other"]
    end

    subgraph ON["true"]
        N1["apiVersions must use maintenance-operator groups<br/>otherwise the render FAILS"]
        N2["Every step gets completionConditionType<br/>metal.cloud.sap/stepN-name-done<br/>or completionConditionTypeOverride"]
        N3["Every non-first step gets readinessGates<br/>previous rendered step with requiredStatus True<br/>or readinessGatesOverride"]
        N4["Generated names gain the step name suffix"]
        N5["bmc-settings-initial is rendered<br/>when its data exists"]
        N6["At runtime a step starts only after the previous<br/>condition is True on the Server"]
    end

    G -->|"false"| OFF
    G -->|"true"| ON
```

Naming convention used throughout the chart: `metal.cloud.sap/step<order>-<stepName>-done`, e.g. `metal.cloud.sap/step1-bmc-settings-initial-done`. `readinessGatesOverride` (set on a `Workflow` step definition — see [Workflow](#workflow--the-static-workflow-shape) below) replaces the auto-computed `readinessGates` outright — only needed for a step that must gate on something other than "the nearest preceding step this model has data for" (e.g. a one-off entry gating on a different model's step).

Chain order and gating when `features.readinessGates.enabled: true` (each completion condition is `metal.cloud.sap/<label>`):

```mermaid
flowchart LR
    S1["1 bmc-settings-initial<br/>BMCSettingsSet<br/>only when readinessGates enabled"]
    S2["2 bmc-version<br/>BMCVersionSet"]
    S3["3 bios-version<br/>BIOSVersionSet"]
    S4["4 bmc-settings<br/>BMCSettingsSet"]
    S5["5 bios-settings<br/>BIOSSettingsSet"]
    S6["6 firmware<br/>FirmwareUpdateSet"]

    S1 -->|"step1-bmc-settings-initial-done"| S2
    S2 -->|"step2-bmc-version-done"| S3
    S3 -->|"step3-bios-version-done"| S4
    S4 -->|"step4-bmc-settings-done"| S5
    S3 -.->|"gate if the model has no step 4"| S5
    S5 -->|"step5-bios-settings-done"| S6

    OFF["readinessGates disabled:<br/>steps render independently,<br/>no gates, no completion conditions"]
```

A step starts only after the previous step's condition is patched as `status: True` on the Server. A step the model has no data for is skipped and the gate falls back to the nearest earlier step that is rendered.

### Server Readiness Rules (`features.serverReadiness`)

Keeps freshly onboarded Servers unclaimable (`metal.ironcore.dev/Uninitialized:NoBind` taint) until the chain above has finished for them. It renders one cluster-scoped `ServerReadinessRule` per model and cluster type, from the same `computedChain` that renders the Sets, so it always matches what is actually deployed.

```yaml
crdVersionControl:
  features:
    readinessGates:
      enabled: true          # required - the rule gates on the published completionConditionTypes (the chart fails otherwise)
    serverReadiness:
      enabled: true          # default false
      enforcementMode: BootstrapOnly
      taint: { key: metal.ironcore.dev/Uninitialized, effect: NoBind }
```

- **Selector**: `labelKeys.type` + `labelKeys.clusterType`, same as the Sets. Servers metal-settings does not manage are never tainted.
- **Conditions**: every *terminal* rendered step, i.e. each step whose `completionConditionType` no other rendered step gates on (all required, `True`). For a linear chain this is the last step (`step6-firmware-done` with firmware on, `step5-bios-settings-done` without it, `step3-bios-version-done` for a model without BIOS settings). Where rules split a chain so several steps run in parallel, all of them are required. Steps whose kind feature is disabled or whose `enabled` is false are not counted.
- **Name**: `<model>-<clusterType>-<hash>`: a shortened, lower-cased model and cluster type plus a hash of the rule's identity and condition set. The name is kept short because metal-operator derives an annotation key from it. `ServerReadinessRule.spec` is immutable, so a changed condition set (e.g. turning firmware on) produces a new rule name instead of a failed update; the old rule is pruned. A duplicate name fails the render.
- **Server subsets**: a condition is required for the whole selection only if some step publishing it is not restricted by `include.servers`. A step that exists only for a server subset (with no sibling rule publishing the same condition for the rest) is ignored, as requiring it would taint the other Servers forever.
- **Limitation**: a step that gates on a condition that no rendered step publishes (e.g. `bmcSettings.enabled=false` while `bios-settings` still gates on `step4-bmc-settings-done`) never starts, so Servers of that model stay tainted. Keep the feature toggles and gates consistent.
- **Deployment**: the rules are cluster-scoped and must be applied to the cluster that runs metal-operator's `Server` objects. The taint is not removed when a rule is deleted.

### Parameters (`parameters`) — user input

Per vendor/model firmware/settings data, keyed by the hardware model name (e.g. `poweredge-r640`):

```yaml
parameters:
  <vendor>:                          # dell | hpe | lenovo
    enabled: bool?                   # optional, default true - skips this whole vendor
    <model>:
      enabled: bool?                 # optional, default true - skips this whole model
      bmc:                           # (or bios:)
        enabled: bool?               # optional, default true - skips this whole domain
        versions:
          <versionKey>:              # e.g. defaultVersion
            version: "..."
            imagePath: "..."         # or imageURI - see Firmware Repository below
            enabled: bool?           # optional, default true - skips just this version variant
        settings:
          <settingsKey>: <fileName>  # shorthand: plain string, enabled=true
          <settingsKey>:             # or an object, when the variant needs its own enabled flag
            settingsFileName: <fileName>  # or settingsContent: <inline YAML>
            enabled: bool?
```

`parameters:` has no `rollouts` key at all (vendor or model level) - every workflow/server routing decision lives in `rollouts.types` instead, keyed off a model's name in a rule's `include`/`exclude` (see [rollouts.types](#rolloutstypes--workflowserver-selection-keyed-by-cluster-type) below).

 `setMetadataName`/`completionConditionTypeOverride`/`readinessGatesOverride` are entirely rendering/selection control, so they are controlled exclusively on the `Workflow` step definition itself — see [Workflow](#workflow--the-static-workflow-shape) below. `serverFilter` is also pure rendering/selection control, but lives on `rollouts.types` rules instead (see [rollouts.types](#rolloutstypes--workflowserver-selection-keyed-by-cluster-type) below) - none of these 4 fields are ever set under `parameters:`.

`enabled` defaults to `true` at every level and cascades down: a disabled vendor/model/domain skips every step under it regardless of its children's own `enabled` values.

**Worked example — `enabled: false` at each of the 5 levels** (all optional/independent, shown together only for illustration — in practice you'd set just ONE of these):

```yaml
parameters:
  dell:                             # vendor level
    enabled: false                  #   -> skips every Dell model entirely
    poweredge-r640:                 # model level
      enabled: false                #   -> skips just this model (bmc AND bios domains)
      bmc:                          # domain level
        enabled: false              #   -> skips just the bmc domain for this model
        versions:
          defaultVersion:
            version: "7.00.00.183"
            imagePath: "/hw-firmware/dell/poweredge-r640/..."
            enabled: false          # versions.<key> level -> skips just bmc-version/bmc-settings
        settings:
          initialSettings:
            settingsFileName: dell-initial-default.yaml
            enabled: false          # settings.<key> level -> skips just bmc-settings-initial
```

A model that needs different settings for different groups of cluster types expresses that via `rollouts.types` rules keyed off its model name — see [rollouts.types](#rolloutstypes--workflowserver-selection-keyed-by-cluster-type) and [UC12](#uc12-different-settings-per-cluster-type-group-for-one-model) — rather than a separate `parameters` entry. ALL of a model's data lives in exactly one `parameters.<vendor>.<model>` block.

### Workflow — the static workflow shape

```yaml
workflow: &workflow
  bmcSettingsInitial:
    order: 1
    kind: BMCSettingsSet
    settingsKey: bmc.settings.initialSettings
    enabled: "{{ .Values.crdVersionControl.features.readinessGates.enabled }}"
  bmcVersion:
    order: 2
    kind: BMCVersionSet
    versionKey: bmc.versions.defaultVersion
  biosVersion:
    order: 3
    kind: BIOSVersionSet
    versionKey: bios.versions.defaultVersion
  bmcSettings:
    order: 4
    kind: BMCSettingsSet
    versionKey: bmc.versions.defaultVersion
    settingsKey: bmc.settings.defaultSettings
  biosSettings:
    order: 5
    kind: BIOSSettingsSet
    versionKey: bios.versions.defaultVersion
    settingsKey: bios.settings.defaultSettings
  firmware:
    order: 6
    kind: FirmwareUpdateSet
    paramsKey: firmware.params.defaultVersion
```

This is the static, vendor/model-agnostic chain shape — order is explicit (the `order:` field, since map iteration in Go templates is key-sorted, not insertion-ordered) and `completionConditionType`/`readinessGates` are computed generically from it, never hand-authored per model.

A step's `versionKey`/`settingsKey` is a fully-qualified relative path `"<domain>.settings.<key>"` / `"<domain>.versions.<key>"` (e.g. `"bmc.settings.initialSettings"` reads `bmc.settings.initialSettings` for whichever vendor/model is currently being rendered). `<domain>` must match the domain implied by the step's own `kind` (`BMC*` -> `bmc`, `BIOS*` -> `bios`) — a mismatch fails the render fast with a clear error, so a copy-paste mistake can't silently resolve the wrong data.

A step's `enabled` field (e.g. `bmc-settings-initial` has one) may instead be a quoted template string tied to another values path (e.g. `"{{ .Values.crdVersionControl.features.readinessGates.enabled }}"`), re-evaluated via `tpl` at render time — a reusable pattern for any future step whose presence should depend on a values field other than `parameters:` data.

A model needing a genuinely different step shape for some of its cluster types (extra/fewer steps, different `versionKey`/`settingsKey` wiring) defines its own named `workflow` variant and references it from `rollouts.types` — see below. A variant may be sparse, defining only the steps that differ, with the rest coming from the shared `workflow` via a sibling rule. Different DATA for the same steps (another version, settings file or firmware params for some servers or cluster types) needs no variant: use a rule's [`overrides:`](#rule-overrides-overrides---different-data-for-specific-servers-no-variant-workflow) block. **Version-kind steps** (`bmc-version`/`bios-version`) have no cluster-type dimension — every `workflow` variant that defines them for a given model must define them identically, **except for `include`/`exclude` `servers`**, which are merged across cluster types (see [Version-kind server filters](#version-kind-server-filters-across-cluster-types)); the chart fails fast at render time if anything else diverges across that model's cluster types.

A step definition may additionally set these 3 OPTIONAL manual-override fields — all pure rendering/selection control, never data, which is why they live here and nowhere under `parameters:` (see [Parameters](#parameters-parameters--user-input) above):

| Field | Effect |
|-------|--------|
| `setMetadataName` | Replaces the auto-computed `<vendor>-<model>(-<clusterType>)` resource name outright. A literal string applies identically to every model that resolves this exact `Workflow` (or variant), so a per-model custom name needs its own named `Workflow` variant referenced via a `rollouts.types` rule scoped to that one model (not a change to the shared `Workflow`). See [setMetadataName](#setmetadataname-custom--dynamic-resource-names) below. |
| `completionConditionTypeOverride` | Replaces the auto-computed `metal.cloud.sap/step{order}-{name}-done` `completionConditionType` outright. |
| `readinessGatesOverride` | Replaces the auto-computed `readinessGates` outright — only needed for a step that must gate on something other than "the nearest preceding step this model has data for". |

```yaml
# A variant that only changes the BIOS settings key. It is sparse: only the step that differs is
# defined, the other steps of the model come from the shared *workflow via a sibling rule
# (see rollouts.types below).
workflowAltBios: &workflowAltBios
  biosSettings:
    order: 5
    kind: BIOSSettingsSet
    versionKey: bios.versions.defaultVersion
    settingsKey: bios.settings.altSettings
    # Only used with readinessGates. A sparse workflow has no preceding step to auto-cascade from,
    # so it repeats the gate the full workflow would compute for this step.
    readinessGatesOverride:
      - type: metal.cloud.sap/step4-bmc-settings-done
        requiredStatus: "True"
    # completionConditionTypeOverride: metal.cloud.sap/manual-bios-settings-done
```

### rollouts.types — workflow/server selection, keyed by cluster type

`rollouts.types` maps every known cluster type to a LIST OF RULES, each shaped `{ filter?: { include?: { models?, resources?, servers? }, exclude?: { models?, resources?, servers? } }, workflow, overrides? }` (`overrides` is optional data for that rule only, see [Rule overrides](#rule-overrides-overrides---different-data-for-specific-servers-no-variant-workflow)):

```yaml
# Chart default catalog: every cluster type the chart knows about (see values.yaml for the actual list).
defaultRollouts:
  types:
    cluster-type-a:                  # one rule, no filter: every model uses the default workflow
      - workflow: *workflow
    cluster-type-b:                  # two rules: model-x's BIOSSettingsSet uses different settings data
      - filter: { exclude: { models: [model-x], resources: [BIOSSettingsSet] } }
        workflow: *workflow
      - filter: { include: { models: [model-x], resources: [BIOSSettingsSet] } }
        workflow: *workflow
        overrides:
          <vendor>:
            model-x:
              bios:
                settings:
                  defaultSettings: alt-settings.yaml
```

A cluster override file sets its own top-level `rollouts.types` (not nested under `defaultRollouts`) - this wins over `defaultRollouts` entirely (the chart itself never defines a top-level `rollouts:` key, so there's nothing for the override to merge against), which is what lets a single override restrict deployment to a subset of the chart's known cluster types.

A rule's `filter` is optional - omitted (or empty) matches every model/kind/server.

**`include`** is the POSITIVE match gate: `include.models`/`include.resources` are lists of model names / kind names (e.g. `BIOSSettingsSet`) - empty/absent means "every model"/"every kind". `include.servers` does NOT gate whether a rule matches (the chart never enumerates real server names, only emits a label selector) - it becomes the base `serverFilter.included` stamped onto every step this rule renders.

**`exclude`** is a NEGATIVE carve-out, evaluated per `(model, kind)` once a rule's `Workflow` is being walked:
- `exclude.models`/`exclude.resources` empty/absent = matches every model/kind (wildcard).
- if a `(model, kind)` matches `exclude` AND `exclude` has no `servers`: that step is suppressed entirely for THAT model only - other models the rule also matches (via `include`, or by not being excluded) still render that kind normally.
- if a `(model, kind)` matches `exclude` AND `exclude` HAS `servers`: the step still renders, but `exclude.servers` is merged into that step's `serverFilter.excluded` (on top of `include.servers`), carving those servers out of this rule's resource while a separate, more specific rule (`include`-scoped to just those servers) covers them instead.
- `exclude` matching a model with NEITHER `resources` NOR `servers` set is a blanket exclusion - the rule doesn't match that model at all (e.g. `exclude: { models: [X] }` alone excludes X entirely from this rule, letting a different rule own X completely).

`exclude`/`include` never flow into the rendered resource themselves (chart-internal only, except `include.servers`/`exclude.servers` which compose into the rendered `serverFilter`) and never affect how a rule's `Workflow` steps are computed (the `readinessGates`/`completionConditionType` cascade stays based on the full, unmodified `Workflow`).

**ALL rules that match a given model are used - not first-match-wins** - so one broad rule with `exclude: { models: [X] }` plus a second rule with `include: { models: [X] }` correctly produce two independent resources for X; similarly one broad rule with `exclude: { models: [X], servers: [nodeA] }` plus a second, narrower rule with `include: { models: [X], servers: [nodeA] }` correctly produce two independent resources that together cover every server of X without overlap, with no separate `parameters` entry needed for the second rule - see [UC13](#uc13-different-settings-for-one-specific-server-within-a-model) below. There is no separate vendor/model-level override cascade - `parameters:` has no `rollouts` key at all; ALL workflow/server routing for a given model happens via a `rollouts.types` rule's `include`/`exclude`.

For a given `parameters.<vendor>.<model>` and a given effective cluster type (a key of whichever `rollouts.types` is in effect), each matching rule's resolved workflow's Settings-kind steps (`BMCSettingsSet`/`BIOSSettingsSet`) render once per (cluster type, matching rule); Version-kind steps (`BMCVersionSet`/`BIOSVersionSet`) render once per model regardless of cluster type/rule - every matching rule's resolved workflow, across every cluster type, must define identical version-kind steps for a given model, apart from their `servers` filters, which are merged (see [Version-kind server filters](#version-kind-server-filters-across-cluster-types)).

How a model is resolved against `rollouts.types`:

```mermaid
flowchart TD
    A["Model in parameters.vendor.model"] --> E{"enabled in (Paramters...) at vendor, model,<br/>domain and variant level?"}
    E -->|"any level false"| X1["Skip: nothing rendered"]
    E -->|"all true or unset"| CT["For each cluster type in the<br/>effective rollouts.types"]
    CT --> RULE["For each rule/filter of that cluster type<br/>ALL matching rules/filter are used, not first match"]
    RULE --> I{"include.models empty<br/>or contains the model?"}
    I -->|"no"| X2["Rule/Filter does not match this model"]
    I -->|"yes"| B{"exclude lists the model with<br/>no resources and no servers?"}
    B -->|"yes, blanket exclusion"| X2
    B -->|"no"| STEP["Walk the rule's workflow steps"]
    STEP --> S{"step kind matches exclude<br/>for this model?"}
    S -->|"no"| RENDER["Render step<br/>include.servers becomes serverFilter.included"]
    S -->|"yes, exclude has no servers"| X3["Suppress this step for this model only"]
    S -->|"yes, exclude has servers"| RENDER2["Render step<br/>exclude.servers added to serverFilter.excluded"]
    RENDER --> K{"Step kind?"}
    RENDER2 --> K
    K -->|"Settings kinds"| PS["One resource per cluster type and matching rule"]
    K -->|"Version kinds"| PV["One resource per model<br/>identical across all rules and cluster types<br/>(server filters merged)"]
```

Cluster types, models and resource kinds are filtered by Helm at render time: they decide which CRs exist. Servers are different. The chart never enumerates real server names, so `include.servers`/`exclude.servers` are not evaluated by Helm; they are copied into the CR's selector as `matchExpressions` on the server-name label (`labelKeys.serverName`), and the operator applies the filter in the cluster. How a rule's servers become the resource's selector:

```mermaid
flowchart LR
    subgraph helm["Helm render time: decides which CRs exist"]
        H1["Cluster type: keys of rollouts.types"]
        H2["Model: parameters plus<br/>include.models and exclude.models"]
        H3["Kind: include.resources and exclude.resources"]
        CR["One CR per model, cluster type and matching rule"]
        SRV["include.servers and exclude.servers<br/>not evaluated by Helm, copied into the CR selector"]
        H1 --> CR
        H2 --> CR
        H3 --> CR
    end

    subgraph sel["Rendered CR selector"]
        ML["matchLabels<br/>labelKeys.type = model<br/>labelKeys.clusterType = cluster type<br/>version kinds: type label only"]
        IN["matchExpressions: server name label In include.servers<br/>only when include.servers is set"]
        NIN["matchExpressions: server name label NotIn exclude.servers<br/>only when exclude matches this model and kind and has servers"]
    end

    subgraph run["In the cluster, at runtime"]
        OP["Operator matches the selector against the labels of Servers or BMCs<br/>only matching ones get the settings or update"]
    end

    CR --> ML
    SRV --> IN
    SRV --> NIN
    ML --> OP
    IN --> OP
    NIN --> OP
```

**Worked example** — a model (`model-x`) needs different BIOS settings on `cluster-type-b` than everywhere else. Its `bmc-settings`/`bmc-version`/`bios-version`/`firmware` steps still come from the one shared `workflow`; only its `BIOSSettingsSet` is split off. The first rule runs every model through the default `workflow` but suppresses `BIOSSettingsSet` for `model-x`; the second rule routes just `model-x`'s `BIOSSettingsSet` through the same `workflow` with an `overrides:` block that replaces the settings data (see [Rule overrides](#rule-overrides-overrides---different-data-for-specific-servers-no-variant-workflow)). A sparse variant workflow such as `workflowAltBios` (see [Workflow](#workflow--the-static-workflow-shape)) is the older, still supported alternative. A cluster override sets this via the top-level `rollouts.types`; see [UC12](#uc12-different-settings-per-cluster-type-group-for-one-model) for the complete values.

```yaml
rollouts:
  types:
    cluster-type-b:
      - filter: { exclude: { models: [model-x], resources: [BIOSSettingsSet] } }
        workflow: *workflow
      - filter: { include: { models: [model-x], resources: [BIOSSettingsSet] } }
        workflow: *workflow
        overrides:
          <vendor>:
            model-x:
              bios:
                settings:
                  defaultSettings: alt-settings.yaml
```

### setMetadataName (custom / dynamic resource names)

By default every chain step's resource gets a generated name (`<vendor>-<model>(-<clusterType>)(-<stepName>)`). Setting `setMetadataName` on a `Workflow` step definition (see [Workflow](#workflow--the-static-workflow-shape) above) overrides this:

- **Settings kinds** (`bmc-settings`/`bios-settings`, rendered once per cluster type): the final name is `"<setMetadataName>-<clusterType>"`.
- **Version kinds** (`bmc-version`/`bios-version`, rendered once per model): `setMetadataName` is used verbatim.

It may contain `{{ }}` Go template expressions, resolved via Helm's `tpl` against the chart's root context before use:

```yaml
setMetadataName: "abc-123"                                 # -> abc-123(-<clusterType>)
setMetadataName: "abc-{{ .Values.global.region }}"         # -> abc-<region>(-<clusterType>)
```

Because `setMetadataName` lives on the shared step definition, a literal string applies identically to every model resolving that `Workflow` (or variant). A per-model custom name therefore needs its own named `Workflow` variant (with `setMetadataName` set on the relevant step) assigned via a `rollouts.types` rule scoped to just that one model — see [UC11](#uc11-give-a-resource-a-custom--dynamic-name) below for a worked example.

Resource names must be unique across the whole chart — a duplicate name (after any `-<clusterType>` suffix) fails the render with an error naming the conflicting entry/model/clusterType.

How the final name is built. `setMetadataName` and `readinessGates` are independent inputs: an explicit name is never touched by `readinessGates`, which only affects generated names.

```mermaid
flowchart TD
    A["Resource name"] --> B{"setMetadataName set on the step?"}
    B -->|"yes"| C["Base = setMetadataName, rendered with tpl"]
    B -->|"no"| D["Base = vendor-model, lower-cased"]
    C --> K
    D --> K{"Rendered per cluster type?<br/>Settings kinds and FirmwareUpdateSet"}
    K -->|"yes"| E["Append -clusterType"]
    K -->|"no, version kinds"| F["No cluster type suffix"]
    E --> G
    F --> G{"Generated base and<br/>readinessGates.enabled?"}
    G -->|"yes"| H["Append -stepName"]
    G -->|"no"| I["Name is final"]
    H --> U
    I --> U
    U{"Name already used by this kind?"}
    U -->|"yes"| X["FAIL: duplicate name, set a unique setMetadataName"]
    U -->|"no"| OK["metadata.name"]
```

### Firmware Repository (`firmwareRepo`)

The `firmwareRepo` configuration controls how firmware image URLs are composed for `BIOSVersionSet` and `BMCVersionSet` resources.

**Default behavior:**
```yaml
firmwareRepo:
  scheme: https          # Protocol (https or http)
  host: repo            # Hostname prefix
  hostOverride: ""      # Optional: override composed hostname
```

**URL composition:**

The firmware image URL is built from:
```
<scheme>://<host>.<global.region>.<global.tld><imagePath>
```

**Example:**
- `firmwareRepo.scheme`: `https`
- `firmwareRepo.host`: `repo`
- `global.region`: `eu-de-1`
- `global.tld`: `cloud.sap`
- `imagePath`: `/hw-firmware/dell/poweredge-r7615/BIOS_123.EXE`

**Result:** `https://repo.eu-de-1.cloud.sap/hw-firmware/dell/poweredge-r7615/BIOS_123.EXE`

**Override for special cases:**

If a cluster needs a completely different firmware repository (not just a different region), use `hostOverride`:

```yaml
firmwareRepo:
  scheme: http
  hostOverride: custom-repo.example.com
```

This bypasses the automatic `host.region.tld` composition.

**Legacy compatibility:**

For backward compatibility, a `versions.<key>` entry can set `imageURI` (full URL) instead of `imagePath`:

```yaml
parameters:
  dell:
    poweredge-r7615:
      bios:
        versions:
          defaultVersion:
            version: "1.11.2"
            imageURI: "https://legacy-repo.example.com/firmware/bios.exe"  # Takes precedence over imagePath
```

When `imageURI` is set, it is used directly and `firmwareRepo` configuration is ignored for that specific variant.

### Region-Specific Settings Overrides (`settingsContent`)

For specific BIOS or BMC settings overrides (stored in other values files), use `settingsContent` to provide inline YAML instead of referencing a bundled file:

**In region-specific values file** :

```yaml
# Define settings content once via YAML anchors, reference multiple times to avoid duplication
_biosSettingsContent:
  myCustomSettings: &myCustomSettings |
    settingsFlow:
    - name: myFlow
      priority: 10
      settings:
        Setting1: Value1
        Setting2: Value2

parameters:
  dell:
    poweredge-r860-custom:
      bios:
        versions:
          defaultVersion:
            version: "2.9.4"
            imagePath: "/hw-firmware/dell/poweredge-r860/BIOS_457WM.EXE"
        settings:
          defaultSettings:
            settingsContent: *myCustomSettings   # Use inline content instead of settingsFileName

# Scope this model's resources to specific nodes via a rollouts.types rule (cluster override shown
# here - this could also live in defaultRollouts.types in values.yaml):
rollouts:
  types:
    cc-kvm-compute:
      - filter:
          include: { models: [poweredge-r860-custom], servers: [node003-bb086, node009-bb086] }
        workflow: *workflow
```


**Behavior:**
- If `settingsContent` is provided, it is used (takes precedence over `settingsFileName`)
- If `settingsContent` is absent, the chart falls back to `settingsFileName` (loads from bundled `bios_settings/` or `bmc_settings/`)
- Use YAML anchors (`&name`) and aliases (`*name`) to define settings once and reference them multiple times — this prevents duplication across region-specific overrides
- Helm deep-merges region-specific values on top of base values, so only override entries that differ

## Use Case Examples

### UC1: Deploy Everything (Default)

Deploy all resources, for every cluster type in the catalog, to all regions:

```yaml
# values.yaml (default)
crdVersionControl:
  features:
    biosSettings:
      enabled: true
# no top-level rollouts: override -> falls back to defaultRollouts.types (the full catalog)
```

### UC2: Scope to the Real Cluster Type(s) (recommended per-cluster override)

Set this in the cluster's own kube-secrets/foundation-deployment values override so only the cluster types that actually exist get a resource:

```yaml
rollouts:
  types:
    sci-k8s-runtime:
      - workflow: *workflow
```

Only the cluster type(s) listed here get Settings resources generated — see [rollouts.types](#rolloutstypes--workflowserver-selection-keyed-by-cluster-type) above for the full rule-list schema.

**Referencing `workflow` and its variants from a separate cluster override file:** reference it as a `tpl`-evaluated string — by render time `.Values` is the fully-merged tree across every values file, so `.Values.workflow` resolves correctly without any duplication:

```yaml
rollouts:
  types:
    sci-k8s-runtime:
      - workflow: "{{ .Values.workflow | toYaml }}"
```

### UC3: Disable a Vendor Entirely

```yaml
parameters:
  hpe:
    enabled: false
```

### UC4: Disable a Specific Model

```yaml
parameters:
  dell:
    poweredge-r7615:
      enabled: false
```

### UC5: Disable Just One Domain for a Model

Keep BMC firmware/settings but skip BIOS entirely for this model:

```yaml
parameters:
  dell:
    poweredge-r7615:
      bios:
        enabled: false
```

### UC6: Disable a Not-Yet-Ready Settings/Version Variant

```yaml
parameters:
  hpe:
    proliant-dl380-gen11:
      bmc:
        settings:
          initialSettings:
            enabled: false
            settingsFileName: hpe-default.yaml
```

### UC7: Combination (Targeted Rollout)

Render exactly one `BIOSSettingsSet`, for Dell PowerEdge R7615 only, control-plane cluster type only:

```yaml
parameters:
  hpe:
    enabled: false
  lenovo:
    enabled: false
  # ... disable every other Dell model too
rollouts:
  types:
    sci-k8s-controlplane:
      - workflow: *workflow
```

### UC8: Disable a Resource Type Entirely

```yaml
crdVersionControl:
  features:
    biosSettings:
      enabled: false

    biosVersions:
      enabled: true

    bmcVersions:
      enabled: true
```

### UC9: Override Region-Specific BMC Settings

In a region-specific values file (e.g., `kube-secrets`), override BMC settings for specific nodes and enable BMC settings deployment:

```yaml
# kube-secrets/values/helm/metalapi/<region>/<cluster>/metal-settings.yaml

# Define BMC settings content once via YAML anchors
_bmcSettingsContent:
  customDellIdrac: &customDellIdrac |
    settingsFlow:
    - name: syslogConfiguration
      priority: 10
      settings:
        SyslogServer: "{{ .Values.clusterConfig.syslogServer }}"
        SyslogPort: 514
    - name: snmpConfiguration
      priority: 20
      settings:
        SnmpCommunity: "public"

crdVersionControl:
  features:
    bmcSettings:
      enabled: true

clusterConfig:
  configMapName: metal-bmc-settings
  syslogServer: "syslog.region-qa-de-1.cloud.sap"

parameters:
  dell:
    poweredge-r860:
      bmc:
        versions:
          defaultVersion:
            version: "7.20.60.50"
            imagePath: "/hw-firmware/dell/poweredge-r860/..."
        settings:
          defaultSettings:
            settingsContent: *customDellIdrac    # Use region-specific BMC settings override
```

This example:
- Defines BMC settings content with templated values (e.g., `{{ .Values.clusterConfig.syslogServer }}`)
- Uses `settingsContent` to override the default `settingsFileName` from the base chart
- Enables `bmcSettings` only in this region (keeps it disabled elsewhere)
- Reuses the same settings across multiple models via YAML anchors

To additionally scope this model's resources to specific nodes, add `filter.include.servers` to the rule (see [UC13](#uc13-different-settings-for-one-specific-server-within-a-model) for the full worked `include`/`exclude` combination):

```yaml
rollouts:
  types:
    cc-kvm-compute:
      - filter:
          include: { servers: [node001-bb001, node002-bb001] }
        workflow: *workflow
```

### UC10: Enable Readiness-Gate Chaining

Chain each model's steps so they run strictly in order, gated on the previous step's completion. Requires `crdVersionControl.apiVersions.*` to already point at metal-maintenance-operator's groups:

```yaml
crdVersionControl:
  apiVersions:
    biosSettingsSet: "system.metal.ironcore.dev/v1alpha1"
    bmcSettingsSet: "baseboard.metal.ironcore.dev/v1alpha1"
    biosVersionSet: "system.metal.ironcore.dev/v1alpha1"
    bmcVersionSet: "baseboard.metal.ironcore.dev/v1alpha1"
  features:
    readinessGates:
      enabled: true
```

See [Readiness-Gate Chaining](#readiness-gate-chaining-apiversions--readinessgates) above for the full behavior.

### UC11: Give a Resource a Custom / Dynamic Name

```yaml
parameters:
  dell:
    poweredge-r770-nic-slot10:
      bios:
        versions:
          defaultVersion:
            version: "1.8.5"
            imagePath: "/hw-firmware/dell/poweredge-r770/BIOS_VTF4T.EXE"
        settings:
          defaultSettings: dell-r770-nic-slot10.yaml
```

`setMetadataName` lives on the `Workflow` step definition, not under `parameters:`, so a custom name for just this model's `bios-settings` step needs its own named `Workflow` variant, assigned via a `rollouts.types` rule scoped to just this model:

```yaml
rollouts:
  types:
    cc-kvm-compute:
      - filter: { exclude: { models: [poweredge-r770-nic-slot10] } }
        workflow: *workflow
      - filter: { include: { models: [poweredge-r770-nic-slot10] } }
        workflow: *workflowR770NicSlot10

workflowR770NicSlot10: &workflowR770NicSlot10
  # ...other steps unchanged (copy from Workflow)...
  biosSettings:
    order: 5
    kind: BIOSSettingsSet
    versionKey: bios.versions.defaultVersion
    settingsKey: bios.settings.defaultSettings
    setMetadataName: dell-poweredge-r770-nic-slot10
```

See [setMetadataName](#setmetadataname-custom--dynamic-resource-names) above for `tpl`-based dynamic naming.

### UC12: Different Settings Per Cluster-Type Group For One Model

Different BIOS tuning per cluster type for the same physical model. Only the `BIOSSettingsSet` is split; every other step stays on the shared `*workflow`. The second rule replaces the settings file for just that model and cluster type via `overrides:` (the equivalent, older way is the sparse `workflowAltBios` variant from [Workflow](#workflow--the-static-workflow-shape), reading a second key such as `bios.settings.altSettings` from `parameters`):

```yaml
rollouts:
  types:
    cluster-type-a:
      - workflow: *workflow          # default settings
    cluster-type-b:
      - filter: { exclude: { models: [proliant-dl560-gen11], resources: [BIOSSettingsSet] } }
        workflow: *workflow
      - filter: { include: { models: [proliant-dl560-gen11], resources: [BIOSSettingsSet] } }
        workflow: *workflow
        overrides:
          hpe:
            proliant-dl560-gen11:
              bios:
                settings:
                  defaultSettings: hpe-dl560-gen11-sci.yaml   # used for cluster-type-b

parameters:
  hpe:
    proliant-dl560-gen11:
      bios:
        settings:
          defaultSettings: hpe-dl560-gen11-latest-kvm.yaml   # used for cluster-type-a
```

### UC13: Different Settings For One Specific Server Within a Model

`include`/`exclude` alone can only scope by model/kind, not by individual server - `servers` is how a rule reaches down to exactly ONE node (not the whole model, not a whole cluster type) without gating whether the rule matches (servers are never known at template time, only forwarded as a label selector). In this example one Dell PowerEdge R770 node (`node004-bb098`) needs a NIC-slot10-specific BIOS settings flow that every other R770 must NOT get.

Splitting only `bios-settings` by server, while every other step (`bmc-settings`/`bmc-version`/`bios-version`/`firmware`) stays uniform across every `poweredge-r770` server, takes just **two** rules, both using the exact same, completely unmodified `*workflow`: one broad rule covering everything for `poweredge-r770` (its `exclude.servers` carves `node004-bb098` out of just its `BIOSSettingsSet` step, leaving every other step, and every other server's `BIOSSettingsSet`, untouched), plus one narrow rule covering only `node004-bb098`'s `BIOSSettingsSet`, whose `overrides:` block (shaped like `parameters:`, see [Rule overrides](#rule-overrides-overrides---different-data-for-specific-servers-no-variant-workflow)) replaces just the settings file for that node. No second `parameters` entry, no variant Workflow, no `order`/`readinessGates` fields:

```yaml
rollouts:
  types:
    cc-ironcore:
      - filter:
          exclude:
            models: [poweredge-r770]
            resources: [BIOSSettingsSet]
            servers: [node004-bb098]
        workflow: "{{ .Values.workflow | toYaml }}"
      - filter:
          include:
            models: [poweredge-r770]
            resources: [BIOSSettingsSet]
            servers: [node004-bb098]
        workflow: "{{ .Values.workflow | toYaml }}"
        overrides:
          dell:
            poweredge-r770:
              bios:
                settings:
                  defaultSettings:
                    settingsFileName: dell-r770-nic-slot10.yaml   # or settingsContent: |  ... inline flow
                    setMetadataName: dell-poweredge-r770-nic-slot10
```

Both rules' `include`/`exclude` only match `poweredge-r770` - every other model is unaffected. The first rule renders `bmc-settings`/`bmc-version`/`bios-version`/`firmware` uniformly for every R770 server, AND renders `BIOSSettingsSet` for every R770 server except `node004-bb098` (its `serverSelector.matchExpressions` end up `NotIn [node004-bb098]`). The second rule renders ONLY `BIOSSettingsSet`, scoped to just `node004-bb098` (`In [node004-bb098]`), with the overridden settings. Because both rules use the same `*workflow`, the second rule's `readinessGates`/`completionConditionType` are exactly those of the broad rule's `bios-settings` step (steps the rule skips only because of `include.resources` still take part in the gate cascade).

In practice, this is the standard pattern for "one specific server within a model needs different data for just one step": a broad rule whose `exclude.servers` carves the kind away from the server, plus a narrow `include`-scoped rule (or more, for more servers) with an `overrides:` block.

The older way - a sparse, one-step Workflow variant carrying its own `order`, `setMetadataName` and `readinessGatesOverride`, plus an extra `parameters` entry for the data - still works and is the right tool when the step SHAPE (not just its data) differs. For this node it would look like this (`parameters.dell.poweredge-r770.bios.settings` gets a second key, `nicSlot10Settings`, pointing at the NIC-slot10 file); since the sparse variant has no preceding step of its own to auto-cascade from, its `readinessGatesOverride` repeats the gate the full workflow computes for this step:

```yaml
workflowR770NicSlot10: &workflowR770NicSlot10
  biosSettings:
    order: 5
    kind: BIOSSettingsSet
    versionKey: bios.versions.defaultVersion
    settingsKey: bios.settings.nicSlot10Settings
    setMetadataName: dell-poweredge-r770-nic-slot10
    readinessGatesOverride:
      - type: metal.cloud.sap/step4-bmc-settings-done
        requiredStatus: "True"
```


#### Rule overrides (`overrides:`) - different data for specific servers, no variant Workflow

A `rollouts.types` rule may carry an `overrides:` block shaped exactly like `parameters:` (`<vendor>` → `<model>` → `bmc`/`bios`/`firmware` → `versions`/`settings`/`params` → key). It is deep-merged over `parameters` **for that rule only** and only for the vendor/model it names, so the rule renders the SAME `workflow` (same steps, same `order`, same `completionConditionType`/`readinessGates`) with different data. Pair it with the usual `exclude`/`include` `servers` rule pair to give specific servers a different version/settings/firmware, e.g. a node that already runs a newer BMC firmware:

```yaml
rollouts:
  types:
    cc-kvm-compute:
      - filter: { exclude: { models: [thinksystem-sr850-v3], resources: [BMCVersionSet], servers: [node004-bb644] } }
        workflow: "{{ .Values.workflow | toYaml }}"
      - filter: { include: { models: [thinksystem-sr850-v3], resources: [BMCVersionSet], servers: [node004-bb644] } }
        workflow: "{{ .Values.workflow | toYaml }}"
        overrides:
          lenovo:
            thinksystem-sr850-v3:
              bmc:
                versions:
                  defaultVersion:                 # same key the step reads, only these fields change
                    version: "RSX332W 8.20 2026-09-29"
                    imagePath: "/hw-firmware/lenovo/thinksystem-sr850-v3/<file>.uxz"
                    setMetadataName: lenovo-thinksystem-sr850-v3-8-20
```

- Works for every rollout kind, since each step reads its data from `parameters`: `versions.<key>` (`version`, `imagePath`/`imageURI`) for `BMCVersionSet`/`BIOSVersionSet`, `settings.<key>` (`settingsFileName`/`settingsContent`, or a bare file name) for `BMCSettingsSet`/`BIOSSettingsSet`, `params.<key>` for `FirmwareUpdateSet`.
- Values are **merged** over the base entry - list only what changes (e.g. just `catalogFile` for a firmware override, or just `settingsContent`). A bare settings file name in `parameters` is treated as `{settingsFileName: <name>}` when the override is a map.
- The override only affects the vendor/model it names; other models matched by the same rule are untouched, so no per-model variant Workflow is needed.
- Every `<vendor>.<model>` under `overrides:` must exist in `parameters:` (the render fails otherwise).
- The overridden resource needs its own name: set `setMetadataName` inside the overridden entry (settings and firmware sets get the cluster type appended, as for any static name). Without it the resource collides with the default one and the render fails.
- `include.resources` selects by KIND. A kind with several steps (`BMCSettingsSet`: `bmcSettingsInitial` and `bmcSettings`) renders all of them in the override rule, so override each step's entry (a `setMetadataName` is enough for an entry that keeps its data).
- A step that a rule skips only because `include.resources` does not list its kind still takes part in the `readinessGates` cascade, so the override rule's `completionConditionType`/`readinessGates` are identical to the default rule's.


#### Version-kind server filters across cluster types

`BMCVersionSet`/`BIOSVersionSet` render once per model and their selector has no cluster-type label, so a server carve-out written under ONE cluster type necessarily applies to that model's servers in every cluster type. Instead of requiring the same `exclude`/`include` rules under every cluster type, the chart merges `servers` for the same version-kind step across all cluster types/rules:

- `exclude.servers`: union. A node excluded under any cluster type is excluded from the model's resource.
- `include.servers`: union, unless some cluster type/rule defines the same step without any `include.servers` (unrestricted), which wins.
- Anything else that differs for the same step (version, image, `readinessGates`, `order`, ...) still fails the render with "resolves differently ... in more than its server filters".

So carving `node004-bb644` out of `thinksystem-sr850-v3`'s `BMCVersionSet` only needs the `exclude`/`include` rule pair under the cluster type the node lives in (e.g. `cc-kvm-compute`); the other cluster types keep their normal rules. A further node in another cluster type is just one more such pair under that type - both nodes end up in the one merged `NotIn` list of the default set and in the `In` list of a shared variant step. Notes:

- A rule's `exclude.models`/`servers` lists may name several models and nodes at once; names that don't belong to a matched model are harmless extras in its `NotIn` list.
- A carved-out node must be covered by a variant step (own step key, a distinct `order`, plus `completionConditionTypeOverride`/`readinessGatesOverride` to keep the readiness chain intact when gates are enabled) or it gets no resource of that kind.
- This merging only applies to the version kinds. Settings kinds and `FirmwareUpdateSet` carry the cluster type in their selector and stay per cluster type.


## Available Cluster Types

`defaultRollouts.types` in `values.yaml` is the full catalog of cluster types the chart knows about; refer to it for the current list.

The top-level `rollouts.types:` (unset by default) is where a real cluster's actual type(s) should be set — see [Cluster-Type Scoping](#cluster-type-scoping-and-enabled-toggles) above. See `parameters:` in `values.yaml` for the full, current vendor/model inventory — static copies here tend to drift out of date as models are added/retired.

## Settings Files

### BIOS Settings (`bios_settings/`)

BIOS settings flow content is stored as flat YAML files under `bios_settings/`, referenced via `settings.<key>` (or a `settingsFileName` on the object form) in `values.yaml`. BIOS settings files are inlined verbatim.

### BMC Settings (`bmc_settings/`)

BMC settings are stored under `bmc_settings/` and also rendered via `tpl`. They may contain `{{ .Values.clusterConfig.* }}` references for the ConfigMap/Secret values. Per-BMC dynamic values (hostname, region, building-block) are resolved at reconcile time via `objectFieldRef` — not Helm templating.

Files used for the `bmc-settings-initial` step (only rendered with `readinessGates` enabled) are referenced through `settings.initialSettings`; all others through `settings.defaultSettings`.

See each model's `parameters.<vendor>.<model>.<bmc|bios>.settings` in `values.yaml` for which file it actually uses, and the `bios_settings/` and `bmc_settings/` directories for the available files.

## CI Integration

The chart includes CI test values in the `ci/` directory for automated testing:

| File | Description |
|------|--------------|
| `test-values.yaml` | Default configuration - deploys all resources |
| `filter-vendor-values.yaml` | Tests scoping to a single vendor (Dell only, via `parameters.<vendor>.enabled`) |
| `filter-targeted-values.yaml` | Tests a targeted rollout (specific vendor + model + cluster type) |

These files are used by [chart-testing](https://github.com/helm/chart-testing) in the CI pipeline to validate:
- Helm chart linting
- Template rendering with different `enabled`/`rollouts.types` configurations

## Testing

Run unit tests with helm-unittest:

```bash
helm unittest .
```

Unit test files are located in `tests/`:

| File | Description |
|------|--------------|
| `bios_settings_test.yaml` | Tests BIOSSettingsSet rendering, `enabled` cascading, `rollouts.types` scoping and rule `overrides` |
| `bios_versions_test.yaml` | Tests BIOSVersionSet rendering, `enabled` cascading and server-filter merging across cluster types |
| `bmc_settings_test.yaml` | Tests BMCSettingsSet rendering, `enabled` cascading, and `rollouts.types` scoping |
| `bmc_versions_test.yaml` | Tests BMCVersionSet rendering, `enabled` cascading, server-filter merging across cluster types and rule `overrides` |
| `firmware_updates_test.yaml` | Tests FirmwareUpdateSet rendering and Dell repository field composition |
| `server_readiness_rules_test.yaml` | Tests ServerReadinessRule rendering (conditions, naming, preconditions) |
| `rollout_permutations_test.yaml` | Tests server carve-outs and rule `overrides` across cluster types, vendors, models and kinds (BMC/BIOS versions, BIOS/BMC settings, firmware), with readiness gates on and off |

## Verifying Rendered Resources

Check resource counts before deploying:

```bash
# Count all BIOS resources
helm template . | grep -c 'kind: BIOSSettingsSet'

# Count Dell-only BIOS resources
helm template . --set parameters.hpe.enabled=false --set parameters.lenovo.enabled=false \
  | grep -c 'kind: BIOSSettingsSet'

# Preview resources scoped to a single real cluster type (requires a full rollouts.types
# override file - see ci/filter-targeted-values.yaml for a worked example)
helm template . -f ci/filter-targeted-values.yaml
```

### Checking a Server's rollout progress (readiness gates enabled)

With `crdVersionControl.features.readinessGates.enabled: true` the chain steps run in order, each one waiting for the previous step's `completionConditionType`. To see which step a Server is in and what is blocked, list the resources the Sets created for it. `BLOCKED=YES` marks a resource that is still `Pending` and carries readiness gates, i.e. it waits for the gate listed in `READINESS_GATES`; the step that is currently running is the one that is `InProgress` with no gates. The resource groups below are the ones used with the gated (`baseboard.`/`system.metal.ironcore.dev`) apiVersions; without gates the same kinds live in `metal.ironcore.dev`.

```bash
N=node001; kubectl get  biosversions.system.metal.ironcore.dev,biossettings.system.metal.ironcore.dev,firmwareupdates.system.metal.ironcore.dev,bmcversions.baseboard.metal.ironcore.dev,bmcsettings.baseboard.metal.ironcore.dev -A -o json \
| jq -r --arg n "${N%-system-*}" '
  ["KIND","NAME","STATE","READINESS_GATES","BLOCKED"],
  (.items[]
   | select((.spec.serverRef.name // .spec.bmcRef.name // "") | . == $n or startswith($n + "-system-"))
   | . as $item
   | ($item.spec.readinessGates // []) as $gates
   | ($item.status.state // "-") as $state
   | [
       .kind,
       .metadata.name,
       $state,
       ($gates | map(.conditionType // .type // tostring) | if length == 0 then "-" else join(", ") end),
       (if ($gates | length) > 0 and $state == "Pending" then "YES" else "-" end)
     ])
  | @tsv' | column -t -s$'\t'
```

Example output for a server that is still in the first step (`bmc-settings-initial` is `InProgress`, everything after it waits for the previous step's condition):

```
KIND            NAME                                                                       STATE       READINESS_GATES                                  BLOCKED
BIOSVersion     dell-poweredge-r7715-bios-version-node001-system-0                   Pending     metal.cloud.sap/step2-bmc-version-done           YES
BIOSSettings    dell-poweredge-r7715-sci-k8s-storage-bios-settings-node001-system-0  Pending     metal.cloud.sap/step4-bmc-settings-done          YES
FirmwareUpdate  dell-poweredge-r7715-sci-k8s-storage-firmware-node001-system-0       Pending     metal.cloud.sap/step5-bios-settings-done         YES
BMCVersion      dell-poweredge-r7715-bmc-version-node001                             Pending     metal.cloud.sap/step1-bmc-settings-initial-done  YES
BMCSettings     dell-poweredge-r7715-sci-k8s-storage-bmc-settings-initial-node001   InProgress  -                                                -
BMCSettings     dell-poweredge-r7715-sci-k8s-storage-bmc-settings-node001            Pending     metal.cloud.sap/step3-bios-version-done          YES
```

Set `N` to the node name (the `-system-<n>` suffix is stripped). A gate such as `step1-bmc-settings-initial-done` is satisfied once the same condition type is `True` on the Server's `status.conditions`.

