# Management CLI Contract

The CLI is an escript REST client, not a second core adapter. It sends HTTPS
requests to the management API and relies on server-side authentication and
authorization. It accepts no raw token argument. Credentials come from
`OPENDSC_TOKEN` or a mode-0600 `--token-file`; `--help` and parse errors list
the available options.

## Global options

| Option | Meaning |
|---|---|
| `--base-url URL` | HTTPS management endpoint; plaintext URLs are rejected |
| `--token-file PATH` | Read a token from a protected file; do not print it |
| `--ca-cert PATH` | Optional additional CA bundle for TLS validation |
| `--expected-version VERSION` | Send `If-Match` for a configuration mutation |
| `--format json\|text` | Select output format; defaults to text |
| `--timeout-ms N` | Bound the HTTP request; timeout is reported as an uncertain result, never success |
| `--token-output PATH` | Required for token create/rotate: exclusively create a mode-0600 file, reject existing files/symlinks before issuing the request, and write the one-time token without printing it |
| `--help` | Show commands and all available options |

## Commands and role policy

| CLI command group | REST operations | Minimum role |
|---|---|---|
| `health live`, `health ready` | GET `/health/live`, `/health/ready` | viewer |
| `peers list`, `peers add`, `peers remove`, `peers enable`, `peers disable` | `/peers*` | viewer for list; administrator for changes |
| `routes show`, `routes replace` | `/routes` | viewer for show; administrator for change |
| `screening show`, `screening replace` | `/policies/screening` | viewer for show; administrator for change |
| `topology show`, `topology replace` | `/policies/topology-hiding` | viewer for show; administrator for change |
| `backends show`, `backends replace` | `/backend-bindings` | viewer for show; administrator for change |
| `config versions`, `config view`, `config rollback` | `/configuration/versions*`, `/configuration/rollback` | viewer for reads; operator for rollback |
| `alarms active`, `alarms history`, `alarms acknowledge` | `/alarms/*` | viewer for reads; operator for acknowledgement |
| `backup list`, `backup view`, `backup create`, `backup restore` | `/backups*` | viewer for list/view; administrator for create/restore |
| `capture start`, `capture stop` | `/captures*` | operator for masked actions; administrator for unmasked start |
| `users list`, `users set-role` | `/users*` | administrator |
| `tokens create`, `tokens rotate`, `tokens revoke` | `/tokens*` | administrator |
| `keys list`, `keys rotate` | `/keys*` | administrator; only operations documented by F14 are exposed |
| `audit history` | GET `/audit` | administrator |

The command names and REST path/method inventory are tested for parity. A
forbidden or failed operation exits non-zero, writes no success-shaped output,
and displays the same problem code/result as REST. Raw tokens are delivered
only once at issuance/rotation, written to the protected `--token-output` file,
and never printed to stdout/stderr or logs. If delivery fails after the server
commits issuance, report the uncertain result with nonsecret metadata; do not
replay issuance or claim that the credential was never created.

Operator rollback is denied when the effective change includes management
users, roles, enabled states, or credentials. Administrator authorization and
the current expected version are required for such a rollback.
