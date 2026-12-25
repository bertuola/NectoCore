# C1a Manifest Data Model

## Application Manifest

| Field | Type | Required | Rules |
|---|---|---:|---|
| `name` | string | yes | Stable application name and unique under `apps/`. |
| `kind` | enum | yes | `core`, `stack`, or `nf`. |
| `version` | string | yes | Application release version. |
| `redundancy` | object | yes | Contains supported modes and default mode. |
| `function` | string | nf only | Network-function group; forbidden for core and stack manifests. |
| `providers` | object | yes | Configuration, catalogue compatibility, event, alarm and backup providers. |
| `events` | string array | yes | Names emitted by the application. |
| `alarms` | string array | yes | Alarm types emitted by the application. |
| `metrics` | string array | yes | Metric names reported by the application. |
| `tables` | array | yes | Named stores owned by the application. |
| `management` | array | yes | HTTP resources contributed by the application. |

## Redundancy Declaration

| Field | Type | Rules |
|---|---|---|
| `modes` | string array | Each item is `A`, `B`, or `C`; no duplicates. |
| `default` | string | Must be present in `modes`. |

## Provider Set

| Field | Type | Rules |
|---|---|---|
| `config_provider` | string | Loadable Erlang module or test replacement module. |
| `catalogue_compat` | string | Existing catalogue snapshot provider. |
| `event_providers` | string array | Each provider contributes event catalogue data. |
| `alarm_providers` | string array | Each provider contributes alarm catalogue data. |
| `backup_items` | string array | Existing backup-item provider modules. |

## Owned Store

| Field | Type | Rules |
|---|---|---|
| `name` | string | ETS table name or persistent store name. |
| `class` | enum | `replicated`, `rebuildable`, or `local`. |

## Management Resource

| Field | Type | Rules |
|---|---|---|
| `method` | string | HTTP method, for example `GET`, `POST`, `PUT`, `PATCH`, or `DELETE`. |
| `path_prefix` | string | Leading-slash path prefix; existing route contract is unchanged. |

## Relationships

- One application manifest owns zero or more events, alarms, metrics, stores and management resources.
- One provider set belongs to one application and can contribute catalogue data.
- Declared event/alarm names must resolve to provider catalogue entries.
- Discovered named ETS/DETS store names must resolve to a valid manifest store declaration.
