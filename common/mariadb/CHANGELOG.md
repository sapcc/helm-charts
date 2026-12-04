# Changelog

## v0.44.2 - 2026/11/30
* MariaDB version updated to [10.11.20](https://mariadb.com/docs/release-notes/community-server/10.11/10.11.20)
* `maria-back-me-up` updated to `10.11-20261130133757`
* updated sidecar images:
  * `mysqld-exporter` updated to `v0.21.0`
  * `user-credentials-updater` updated to `python3.13-alpine3.24-20261112052137`
* chart version bumped

## v0.44.1 - 2026/10/15
* move the `metrics` (mysqld-exporter) sidecar probes to `metrics.livenessProbe` / `metrics.readinessProbe`; leave them empty by default
  * MariaDB readiness depends on the metrics sidecar readiness
  * a failed probe might restart the exporter and make the database unavailable
* chart version bumped

## v0.44.0 - 2026/10/01
* truncate the active slow-query log during the run once it exceeds `slow_query_log.rotation.max_size_mb` (default 1024), checked every `interval_seconds` (default 300) by a `slow-log-rotator` sidecar; `keep_previous` (default true) retains one `*.1` copy
* the rotator runs as a native sidecar when `global.mariadb.native_sidecar.enabled`, otherwise as a regular sidecar container
* chart version bumped

## v0.43.0 - 2026/09/24
* prune slow-query logs older than `slow_query_log.cleanup.max_age_days` (default 14) on pod init
* optionally write the slow query log to a dedicated PVC (`slow_query_log.persistence`); it is written per-pod as `<dir>/<pod>-slow.log` so `cleanup` prunes it across restarts, and the PVC auto-provisions as `<release>-mariadb-logs` by default
* opt-in data-PVC free-space alert at `alerts.pvc_free_enabled` (threshold `alerts.pvc_free_threshold`, default 0.20; severity `alerts.pvc_free_severity`, default warning)
* fix `context` label typo (`datbase`) on the too-many-connections alert
* chart version bumped

## v0.42.3 - 2026/09/23
* add `tolerations` value (default `[]`) to `deployment.yaml` and `sync-statefulset.yaml`
* chart version bumped

## v0.42.2 - 2026/08/25
* MariaDB version updated to [10.11.19](https://mariadb.com/docs/release-notes/community-server/10.11/10.11.19)
* `maria-back-me-up` updated to `10.11-20260825091346`
* chart version bumped

## v0.42.1 - 2026/08/20
* `maria-back-me-up` updated to `10.11-20260820143216` with ceph-s3 fixes
* updated optional `go-maria-sync` deployment image tag
* updated sidecar images:
  * `mysqld-exporter` updated to `v0.20.0`
  * `mariadb-credentials-updater`
  * `pod-readiness`
* chart version bumped

## v0.42.0 - 2026/07/13
* support SSE-C for Ceph S3 backup uploads
  * default at `global.mariadb.backup_v2.ceph_s3.sse_customer_key`
  * per-target override at `global.mariadb.backup_v2.ceph_s3.targets[].sse_customer_key` (set to `""` to opt out of an inherited default)
* chart version bumped

## v0.41.0 - 2026/07/06
* support configurable S3 object lock on backup uploads
  * default at `backup_v2.object_lock.{enabled,lock_mode,retention_days}`
  * per-target overrides at `global.mariadb.backup_v2.aws.object_lock` and `global.mariadb.backup_v2.ceph_s3.targets[].object_lock`
* `maria-back-me-up` updated to `10.11-20260706142324` for object-lock upload support
* chart version bumped

## v0.40.0 - 2026/07/03
* optionally cohost the mariadb and the mariadb-backup pods on the same node via the `.Values.backup_v2.cohost_with_mariadb` flag
* chart version bumped

## v0.39.0 - 2026/06/22
* support multiple Ceph S3 backup targets via `global.mariadb.backup_v2.ceph_s3.targets`
* drop `global.mariadb.backup_v2.ceph_s3.{endpoint,region,bucket_name,aws_access_key_id,aws_secret_access_key}` keys
* chart version bumped

## v0.38.2 - 2026/06/16
* use global.mariadb.backup_v2 for ceph s3 access and secret key
* chart version bumped

## v0.38.1 - 2026/06/11
* `maria-back-me-up` updated to `10.11-20260611113653`
  * fixes aws s3 upload
* chart version bumped

## v0.38.0 - 2026/06/03
* MariaDB version updated to [10.11.18](https://mariadb.com/docs/release-notes/community-server/10.11/10.11.18)
* `maria-back-me-up` updated to `10.11-20260603173712`
* chart version bumped

## v0.37.0 - 2026/05/21
* MariaDB version updated to [10.11.17](https://mariadb.com/docs/release-notes/community-server/10.11/10.11.17)
* `maria-back-me-up` updated to `10.11-20260521084302`
* `user-credential-updater` updated to `python3.13-alpine3.23-20260506191108`
* `pod-readiness` updated to `20260521132613`
* chart version bumped

## v0.36.0 - 2026/05/14
* skip mariadb PVC mount in backup deployment when access modes don't include `ReadWriteMany`
* `maria-back-me-up` updated to `10.11-20260515121634`
* chart version bumped

## v0.35.1 - 2026/05/06
* fixed pvc storage_class templating
* chart version bumped

## v0.35.0 - 2026/04/14
* add Ceph S3 storage backend support for backup-v2
* fix Swift template to use `values.yaml` fields instead of hardcoded values
* chart version bumped

## v0.34.0 - 2026/04/01
* remove unneeded privileges from the `backup` user
* add `replace_grants` user option: when `true`, revokes all existing privileges before re-granting
* add missing `serviceAccount` configuration for backup-v2 deployment
* `maria-back-me-up` updated to `10.11-20260409091116`
* chart version bumped

## v0.33.1 - 2026/03/27
* updated sidecar image:
  * `mysqld-exporter` image updated to `0.19.0`
* chart version bumped

## v0.33.0 - 2026/03/03
* Add InnoDB buffer pool Prometheus alerts: `MariaDBBufferPoolNearlyFull` (warning, < 10% free) and `MariaDBBufferPoolExhausted` (critical, < 2.5% free)

## v0.32.0 - 2026/02/10
* MariaDB version updated to [10.11.16](https://mariadb.com/docs/release-notes/community-server/10.11/10.11.16)
* `maria-back-me-up` updated to `20260210150801`
* `user-credential-updater` updated to `python3.13-alpine3.23-20260207085008`
* `pod-readiness` updated to `20260210104857`
* `go-maria-sync` updated to `20260205163034`
* chart version bumped

## v0.31.0 - 2025/11/26
* Fixed `go-maria-sync` preStop hook command to use `sh` instead of `bash`
* Added an option to scale down `go-maria-sync` statefulset instead of removing it.

Example:
```yaml
mariadb:
  sync:
    enabled: true
    replicas: 0
```

## v0.30.0 - 2025/11/10
* MariaDB version updated to [10.11.15](https://mariadb.com/docs/release-notes/community-server/10.11/10.11.15)
  * several InnoDB fixes
* `maria-back-me-up` updated to `20251111085940`
* `user-credential-updater` updated to `python3.13-alpine3.22-20251015235217`
* `pod-readiness` updated to `20251110100847`
* chart version bumped

## v0.29.0 - 2025/10/28
* Add an option to run all sidecar containers as a native sidecar.

This option is enabled by default.

Example configuration values:
```yaml
global:
  mariadb:
    native_sidecar:
      enabled: true
```

## v0.28.1 - 2025/10/27
* mysqld-exporter now collects data from mysql.user table

New metrics available:
```
mysql_mysql_max_connections
mysql_mysql_max_questions
mysql_mysql_max_updates
mysql_mysql_max_user_connections
```

## v0.28.0 - 2025/10/22
* Added an option to run `go-maria-sync`, which could be used to populate empty database with the backup and binary log of another database.

Example:
```yaml
mariadb:
  sync:
    enabled: true
    backup:
      service: test
      swift:
        password: swiftBackupPassword
    source:
      host: some-database-mariadb
      password: sourceRootPassword
    target:
      host: test-mariadb
      password: targetRootPassword
    databases:
      - test
```

## v0.27.4 - 2025/09/29
* updated sidecar images:
  * `mysqld-exporter` image updated to `0.18.0`
  * `maria-back-me-up` image updated to `20250929115625`
  * `user-credentials-updater` image updated to `python3.13-alpine3.22-20250818200546`
  * `pod-readiness` image updated to `20250929115624`
* chart version bumped

## v0.27.3 - 2025/09/24
* Add an option to enable `owner-info` dependency chart to be able to install `mariadb` as a stand-alone chart
* chart version bumped

## v0.27.2 - 2025/08/23
Add missing secret resolve in `init.sql`, when user is disabled, so the generated comment would contain the actual username instead of the vault reference if the vault secret is being used for the username value
* chart version bumped

## v0.27.1 - 2025/08/13
* MariaDB version updated to [10.11.14](https://mariadb.com/docs/release-notes/community-server/mariadb-10-11-series/mariadb-10.11.14-release-notes)
  * several critical (InnoDB) fixes
* chart version bumped

## v0.27.0 - 2025/07/31
* Added an option to drop the database user using the values configuration

Example:
```yaml
mariadb:
  users:
    test:
      enabled: false
```
This will result in the `test` user being dropped from the MariaDB.

## v0.26.1 - 2025/07/22
* `maria-back-me-up` updated to `20250722132533`
* chart version bumped

## v0.26.0 - 2025/07/22
* MariaDB `userstat` plugin is enabled
* mysqld-exporter now collects user statistics
* chart version bumped

## v0.25.1 - 2025/07/09
* Set `kubectl.kubernetes.io/default-container` annotation for all chart deployments, cronjobs and jobs
* chart version bumped

## v0.25.0 - 2025/07/02
* MariaDB version updated to [10.11.13](https://mariadb.com/kb/en/mariadb-10-11-13-release-notes/)
  * See https://mariadb.com/kb/en/changes-improvements-in-mariadb-1011/
* mysql-exporter version updated to [v0.17.2](https://github.com/prometheus/mysqld_exporter/releases/tag/v0.17.2)
* chart version bumped

## v0.24.2 - 2025/05/27
* MariaDB version bumped to [10.6.22](https://mariadb.com/kb/en/mariadb-10-6-22-release-notes/)
  * InnoDB race condition has been fixed
  * [CVEs fixed](https://mariadb.com/kb/en/security/#full-list-of-cves-fixed-in-mariadb):
    * [CVE-2025-30722](http://cve.mitre.org/cgi-bin/cvename.cgi?name=CVE-2025-30722)
    * [CVE-2025-30693](http://cve.mitre.org/cgi-bin/cvename.cgi?name=CVE-2025-30693)
    * [CVE-2023-52970](http://cve.mitre.org/cgi-bin/cvename.cgi?name=CVE-2023-52970)
    * [CVE-2023-52969](http://cve.mitre.org/cgi-bin/cvename.cgi?name=CVE-2023-52969)
* chart version bumped

## v0.24.1 - 2025/05/14
* Set `max_connect_errors` option in my.cnf to maximal possible value `4294967295`.
* Set `skip_name_resolve` option to `ON` and `host_cache_size` to 0.

This will prevent blocking database connections because of the failed monitor checks or other network issues.

See related documentation at https://mariadb.com/kb/en/server-system-variables/#max_connect_errors

## v0.24.0 - 2025/04/16
* MariaDB has been updated to the 10.6.21 version
  * delete removed `innodb_thread_concurrency` variable from my.cnf

See related documentation at https://mariadb.com/kb/en/upgrading-from-mariadb-10-5-to-mariadb-10-6/

The default value of the `old_mode` variable is `UTF8_IS_UTF8MB3` until MariaDB 11.2.

## v0.23.0 - 2025/04/10
* reloader annotation has been added to the backup-v2 deployment, so backup-v2 deployment always uses updated credentials

## v0.22.0 - 2025/04/09
* delete unmanaged localhost users like 'username'@'localhost'

Previously, init.sql script was creating a pair of users: 'username'@'%' and 'username'@'localhost'. The second one stopped being managed since the introduction of granular user configuration in 2022. These @'localhost' users will be removed now.

## v0.21.0 - 2025/04/08
* remove version label from mariadb deployment pod template and related configmaps to avoid unnecessary database restarts on simple chart version update

## v0.20.0 - 2025/04/03
* add `renameCheckConstraints`  job, which allows to rename constraints, created by sqlalchemy with names like `CONSTRAINT_*`, to constraints with a unique name, as MySQL does

Context: by default, alembic migrations creating a boolean column causes sqlalchemy to create a check constraint without a specified name like this:
```sql
CONSTRAINT `CONSTRAINT_1` CHECK (`enabled` in (0,1))
```
MariaDB's default behavior is to name constraints like 'CONSTRAINT_1', 'CONSTRAINT_2', and so on. The constraint name being unique per table.
The default behaviour of MySQL (or Percona Server / Percona XtraDB Cluster) is to name constraints like 'table_chk_1', 'table_chk_2', and so on. The constraint name must be unique per database.
This makes data migration from MariaDB to MySQL impossible without renaming constraints, because mysqldump of MariaDB contains many non-unique constraint names.
To solve this problem and make a database dump compatible with MySQL, these constraints should be renamed (recreated) using unique names.

### Job configuration example
```yaml
job:
  renameCheckConstraints:
    enabled: true
```

## v0.19.1 - 2025/04/02
* `set-root-password` init container now always tries to create `'root'@'localhost'` and `'root'@'%'` user if it doesn't exist
  * this helps to avoid lock-out issue, if this user was previously deleted

## v0.19.0 - 2025/03/25
* Remove the following internal helm template helper functions:
  * `keystone_url`
  * `mariadb.db_host`
  * `mariadb.root_password`
  * `mariadb.resolve_secret`

## v0.18.2 - 2025/03/21
* add missing headers to the mariadb-credential-updater.py
* remove unused `credentialUpdater.enabled` option from values - this sidecar is non-optional

## v0.18.1 - 2025/03/21
* make backup storage to AWS and Swift flexibel via enablement in `backup-v2` configuration

## v0.18.0 - 2025/03/07
* add credential-updater sidecar, that reapplies init.sql on the detected change
* make init.sql not optional
* remove pre-change job, because it's no longer needed with the above sidecar
* add missing owner labels to initdb secret

## v0.17.3 - 2025/03/06
* start database with init.sql to always update root password on start

## v0.17.2 - 2025/03/05
* use `shared-app-images/alpine-kubectl` image for pre-change job instead of outdated `unified-kubernetes-toolbox`, that is supposed to be used in CI

## v0.17.1 - 2025/03/04
* use local unix_socket connection for all status checks and mysqld_upgrade
  * this would allow to change root password without intermittent liveness check failure
  * this would allow to use `'` and `\` in root password in mysqld_upgrade
* use monitor user with limited privileges for metrics sidecar

## v0.17.0 - 2025/02/27
* use custom entrypoint script for mariadb deployment
  * remove non-optional and `healthcheck` user creation

## v0.16.10 - 2025/02/27
* verbose logging option for the analyzetables job added
* chart version bumped

## v0.16.9 - 2025/02/26
* maintenance job configmap condition fixed
* chart version bumped

## v0.16.8 - 2025/02/25
* maintenance job configmap name fixed
* chart version bumped

## v0.16.7 - 2025/02/25
* `pod-readiness` updated to `20250225131500`

## v0.16.6 - 2025/02/24
* mysqld_exporter updated to [0.17.1](https://github.com/prometheus/mysqld_exporter/releases/tag/v0.17.1)
* chart version bumped

## v0.16.5 - 2025/02/21
* add `lost+found` to `ignore_db_dirs` list
* chart version bumped

## v0.16.4 - 2025/02/21
* fix maria-back-me-up alert rules

## v0.16.3 - 2025/02/19
* fix names of the maintenance cronjob resources
  * make cm names unique
* chart version bumped

## v0.16.2 - 2025/02/14
- maintenance job added
  - currently the [analyze table](https://mariadb.com/kb/en/analyze-table/) task is supported
  - the[README.md](README.md#analyzetable) is updated with the new maintenance job details
- chart version bumped

## v0.16.1 - 2025/02/18
* enquote password in /root/.my.cnf
  * this would allow to use `=` and `#` symbols in password
* chart version bumped

## v0.16.0 - 2025/02/17
* remove user and password from readiness and liveness probes
  * `/root/.my.cnf` is used instead
  * this helps avoiding problems with shell escaping and showing passwords in the processlist of the k8s nodes
* chart version bumped

## v0.15.5 - 2025/02/14
* `maria-back-me-up` (backup-v2) oauth secret moved to a separate `Secret`
* chart version bumped

## v0.15.4 - 2025/02/07
* MariaDB version bumped to [10.5.28](https://mariadb.com/kb/en/mariadb-10-5-28-release-notes/)
  * several fixes for INNODB and other components
  * memory leaks have been fixed
  * [CVE-2025-21490](http://cve.mitre.org/cgi-bin/cvename.cgi?name=CVE-2025-21490) has been fixed
    * a DOS can be triggered from an unauthorized connection
* chart version bumped

## v0.15.3 - 2025/01/14
- fixed service selector: added `app.kubernetes.io/instance` label to make service target specific service instance
- chart version bumped

## v0.15.2 - 2024/11/29
- `app` selector label returned, because deployment selector is immutable
- chart version bumped

## v0.15.1 - 2024/11/28
* mysqld-exporter version bumped to `0.16.0`
* mysqld-exporter `collect.info_schema.innodb_tablespaces` collector enabled

## v0.15.0 - 2024/10/18
* MariaDB version bumped to `10.5.27`
* version info added to labels
  * to allow gatekeeper rules based on them
* old (non-standard) labels removed
* chart version bumped

### label example
```yaml
labels:
  app.kubernetes.io/name: mariadb
  app.kubernetes.io/instance: keystone-mariadb
  app.kubernetes.io/component: mariadb-deployment-database
  app.kubernetes.io/part-of: keystone
  app.kubernetes.io/version: 10.5.27
  app.kubernetes.io/managed-by: "helm"
  helm.sh/chart: mariadb-0.15.0
```
### removed labels
```yaml
labels:
  app: keystone-mariadb
  name: keystone-mariadb
  component: keystone
  system: openstack
  type: database
  chart: "mariadb-0.15.0"
  release: "keystone"
  heritage: "Helm"
```

### Prometheus label names that must be updated
These labels must be updated if you use them in your Prometheus alerts definitions.
- `app` must be `app_kubernetes_io_instance`
- `component` must be `app_kubernetes_io_name`
