# Bloodtrail

Bloodtrail is a self-hosted error tracker, written in Blood, for teams that want an alternative to Sentry or Rollbar.
The goal is 1:1 compatibility with Sentry's DSN ingestion API: use an existing Sentry SDK, change its DSN to Bloodtrail, and keep the same event submission behavior.
The UI should make it easy to find an issue, inspect its stack trace, and see when it last occurred.

**Status:** Project scaffold only. Event ingestion, storage, and the UI are not implemented yet.

## Local development

Use Blood 0.0.30 and a supported Clang toolchain.

```sh
blood check
blood lint
blood test
blood run
```

`blood run` prints a greeting. It does not start a server yet.
