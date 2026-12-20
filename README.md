# ninja-contract

The shared format that services use to report events and expose stats. Services emit in this shape; the notify hub decides where each event goes. Nothing in this repo knows about Discord, ntfy or any other destination.

## What is here

| Path | Purpose |
|---|---|
| `schema/event.v1.json` | One event: something a person should know about |
| `schema/stats.v1.json` | The response a service returns from `GET /stats` |
| `examples/` | Valid payloads, checked against the schemas in CI |
| `clients/rust`, `clients/python` | Thin clients (not written yet) |

## Compatibility rules

1. Within a major version, changes are additive only: new optional fields, new suggested values.
2. Receivers ignore fields they do not recognise.
3. Senders never rely on a receiver understanding an optional field.
4. A breaking change means a new major version and a new schema file (`event.v2.json`). The hub accepts the current and the previous major.

## Events

Required: `v`, `id`, `service`, `kind`, `severity`, `title`, `occurred_at`.

Optional: `host`, `state`, `needs_action`, `body`, `quote`, `url`, `fields`, `dedupe_key`, `expires_in_seconds`, `group`.

### Severity

| Value | Meaning |
|---|---|
| `info` | For the record |
| `warn` | Look when convenient |
| `error` | Something failed |
| `critical` | Needs attention now |

### Needs action

`needs_action: true` means work is waiting on a person. It is separate from severity: a plan awaiting approval is `info` and still needs action.

### Open and resolved

Events that share a `dedupe_key` are the same ongoing thing. Send `state: "resolved"` with the same key to close it. A resolved event must carry a `dedupe_key`.

### Expiry

An open event can carry `expires_in_seconds`. The sender repeats the event while the problem lasts; if the repeats stop, the receiver closes it once that time has passed. A lost `resolved` event then cannot leave something open for ever. An event with `expires_in_seconds` must carry a `dedupe_key`, so repeats can be matched.

### Group

`group` ties together every event about one piece of work, such as all the events of one task. It is wider than `dedupe_key`: a task can have several things open and resolved over its life, and they all share one group.

### Wording belongs to the sender

The sender writes `title`, `body`, `fields` and `url`. A receiver chooses layout and destination, and never rewrites the words. Nothing in an event names a destination: no channel names, colours or emoji codes.

### Ids

`id` is any string that is unique per event. A sender should build it from what happened, for example `run:4627:end` or `gate:301`, so the same event sent twice carries the same id and a receiver drops the repeat. A random UUID also works.

### Plain text and quoted text

Every text field is plain text. A receiver must not let any of it trigger a mention, a link preview or formatting.

`quote` holds text the sender did not write itself, such as an agent's summary or a reviewer's note. A receiver shows it inert, for example in a code block. The sender still cuts it to length and removes secrets before sending.

### Times in fields

A key in `fields` that ends in `_at` holds an RFC 3339 time, for example `"resets_at": "2026-01-18T21:00:00Z"`. A receiver may show it in the reader's own time zone. Do not write a time into `title` or `body` in a format only one destination understands.

### Naming

- `service`: lowercase with hyphens, for example `example-api`.
- `kind`: lowercase and dot-separated, noun first, for example `upload.failed`, `plan.waiting`.

## Stats

Each stat describes itself with a `name`, `label`, `value` and `kind`, so a reader can display it without knowing the service.

- `name` is the stable identifier that rules and dashboards refer to. Do not rename it.
- `label` is for people and is safe to change.
- `kind` is `gauge`, `counter` or `state`.

### Pull or push

A service can serve this response from `GET /stats`, or push the same body to the hub on a timer. A pushing sender sets `expires_in_seconds`; if no newer report arrives in that time, the hub treats it as silent. A host agent uses `host` to say which machine the stats describe.

## Checking the examples

```
pip install -r requirements-dev.txt
python3 scripts/validate.py
```

## Versioning and pinning

One semver tag covers the schemas and all clients. Services pin an exact tag.

Rust:

```toml
ninja-contract = { git = "https://github.com/NinjaGoldfinch/ninja-contract", tag = "v0.1.0" }
```

Python:

```
ninja-contract @ git+https://github.com/NinjaGoldfinch/ninja-contract@v0.1.0#subdirectory=clients/python
```

These lines work once the clients exist.

## Keep examples generic

This repo is public. Examples use made-up service names, hosts and URLs.

## Releasing

```
scripts/release.sh v0.1.0
```

Release tags are permanent: a pushed tag cannot be moved or deleted, because every service pins one.

## Licence

MIT. See `LICENSE`.
