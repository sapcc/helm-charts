# Keystone

This chart deploys Keystone's API, a role-assignment repair CronJob, and their
database/cache dependencies. Startup and upgrade ordering is implemented by
ordinary Kubernetes Jobs and `kubernetes-entrypoint` dependency checks.

## Jobs

- **`job-bootstrap`** runs native and extension bootstrap once the database and
  cache Services are ready. It does not wait for other Jobs.
- **`db-expansion`** runs full `db_sync` on installation and
  `db_sync --expand` on upgrade, once the database Service is ready.
- **`job-creds-migrate`** re-encrypts credentials with the current primary key
  in a separate Job, once the database Service is ready.
- **`db-contraction`** runs after expansion on upgrades. It waits for
  bootstrap and credential migration. Its `kubernetes-entrypoint` init container
  also waits for the target API Deployment to converge and the repair CronJob
  to reach the target revision with no unfinished older Jobs. It then runs
  `db_sync --contract` and verifies the final schema.
- **`repair-assignments`** is scheduled by its CronJob. Each run waits for
  expansion and bootstrap before repairing role assignments.

The initialization/expansion Job retains the existing pre-migration
`keystone-status upgrade check` (warnings are accepted) and post-migration
`keystone-manage doctor` diagnostics. These checks are not yet consolidated.

## Dependencies

Solid arrows show Job/Service prerequisites; dashed arrows show resource-state
checks. Transitive dependencies are omitted. Job names include the release name
and Helm revision. The API never waits for contraction.

Contraction uses `DEPENDENCY_DEPLOYMENT_JSON` and `DEPENDENCY_CRONJOB_JSON`
with release/revision labels on the Deployment and CronJob's top-level metadata.
The CronJob's Job template carries the same labels to identify older Jobs;
current-revision repair Jobs can run without blocking contraction. The configured
`kubernetes-entrypoint` image must support these release-aware dependencies.

Complete an upgrade before starting the next: previous-revision Jobs are not
retained when Helm replaces them, and migration scripts in the shared
`keystone-bin` ConfigMap are updated in place rather than pinned to a revision.

Database migrations run on every installation and upgrade. Installation uses
a full synchronization and does not need a separate contraction Job.

### Installation

```mermaid
flowchart TD
    DB[Database] --> MIG[db-expansion]
    DB --> BOOT[job-bootstrap]
    CACHE[Memcached] --> BOOT
    DB --> CREDS[job-creds-migrate]
    BOOT --> API[API]
    MIG --> API
    BOOT --> REPAIR[repair-assignments Job]
    MIG --> REPAIR
```

### Upgrade

```mermaid
flowchart TD
    DB[Database] --> MIG[db-expansion]
    DB --> BOOT[job-bootstrap]
    CACHE[Memcached] --> BOOT
    DB --> CREDS[job-creds-migrate]
    BOOT --> API[API]
    MIG --> API
    BOOT --> REPAIR[repair-assignments Job]
    MIG --> REPAIR
    BOOT --> CONTRACT[db-contraction]
    CREDS --> CONTRACT
    API -.-> CONTRACT
    CRON[repair-assignments CronJob] -.-> CONTRACT
    OLD_REPAIR[Older repair-assignments Jobs finished] -.-> CONTRACT
```
