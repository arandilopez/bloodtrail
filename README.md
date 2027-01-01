# Bloodtrail

Bloodtrail is a self-hosted error tracker written in Blood.
The long-term goal is to let existing Sentry SDK integrations keep sending errors after changing only their DSN.

The first milestone supports exception envelopes from `@sentry/node` 11.30.0 for one configured project.
Bloodtrail stores the event ID and full event JSON in SQLite, including the exception and stack trace when the SDK sends them.
There is no account setup, project management, or UI yet.
Browser SDKs, the legacy `/store/` endpoint, and non-error envelopes are not supported in this milestone.

## Run locally

Install Blood 0.0.30 and a supported Clang toolchain.

```sh
export BLOODTRAIL_PROJECT_ID=42
export BLOODTRAIL_PUBLIC_KEY=0123456789abcdef0123456789abcdef
install -d -m 700 "$HOME/.local/state/bloodtrail"
export BLOODTRAIL_DB="$HOME/.local/state/bloodtrail/events.sqlite3"
export BLOODTRAIL_PORT=8080
blood run
```

The project ID must contain digits, and the public key must be alphanumeric.
The port defaults to `8080` if not set.
Replace the example key for your deployment.
For an existing Node.js integration, set its DSN to `http://0123456789abcdef0123456789abcdef@127.0.0.1:8080/42` and trigger an exception.

Bloodtrail binds to loopback and limits each request body to 1 MiB, before and after optional gzip decompression.
For remote apps, use a reverse proxy with HTTPS, rate limits, and the same request size limit.
Use a private, persistent directory for the database and its SQLite sidecar files.
Only the Bloodtrail operator and process should be able to read or write these files.
The DSN key is public to the sender; it is not a user password or a substitute for network controls.

Use a SQLite client to verify that an event arrived:

```sh
sqlite3 "$BLOODTRAIL_DB" 'SELECT project_id, event_id FROM events;'
```

## Test

```sh
blood check
blood lint
blood test
npm --prefix test/e2e ci
ruby test/e2e/ingestion.rb
```

The end-to-end test also requires Node.js 22.12 or later on the 22.x line, or Node.js 23.2 or later, plus npm, Ruby, and the `sqlite3` CLI.
It captures a real exception using the pinned SDK, restarts Bloodtrail, and checks the stored stack trace.
It also checks request rejection and SQLite write failure.
