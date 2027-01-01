---
title: Sentry DSN Error Ingestion - Plan
type: feat
date: 2027-01-01
topic: sentry-dsn-ingestion
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-brainstorm
execution: code
---

# Sentry DSN Error Ingestion - Plan

## Goal Capsule

- **Objective:** Prove that an app using Sentry's Node.js SDK can send an error to self-hosted Bloodtrail by changing only its DSN, and that Bloodtrail retains the error after restart.
- **Means:** Sentry-compatible HTTP ingestion and SQLite storage.
- **Product authority:** The confirmed requirements below govern ingestion only. Account setup, project management, and the UI are not active scope.
- **Open blockers:** None before planning.

## Product Contract

### Summary

Bloodtrail will accept an error from the official Sentry SDK for Node.js over HTTP and store it under a preconfigured project in SQLite.
The first test verifies one SDK version and the error data that arrives, not full Sentry compatibility.

### Problem Frame

A team moving from Sentry needs to know whether its existing error reporting still works without changing application code.
A handcrafted HTTP request can test the endpoint but does not prove that an existing SDK sends an error successfully.

### Key Decisions

- **Node.js first.** Prove the server-to-server path before adding browser or other SDK coverage. Governs R2.
- **Preconfigured project.** Verify ingestion without waiting for account setup or project management. Governs R1.
- **SQLite.** Keep event data on the self-hosted instance without a separate database service. Governs R5.

### Requirements

**HTTP and project routing**

- R1. A self-hosted operator can start the Bloodtrail HTTP service with a preconfigured project and its DSN, without using an account or a UI.
- R2. Bloodtrail accepts an error envelope from one supported version of the official Sentry SDK for Node.js when an existing integration changes only its DSN.
- R3. Bloodtrail rejects an error request if the project is unknown or its DSN key does not match the project, without storing the event.
- R4. Bloodtrail rejects malformed error requests without storing an event.

**Storage and acknowledgment**

- R5. Bloodtrail stores each accepted error in SQLite under the matching project and preserves its event ID, exception, and stack trace across a service restart.
- R6. Bloodtrail acknowledges an error as accepted only after the SQLite write succeeds.

### Actors

- A1. Self-hosted operator: runs Bloodtrail and provides the preconfigured project DSN.
- A2. Application developer: points an existing Node.js integration at Bloodtrail by replacing its DSN.
- A3. Official Sentry SDK for Node.js: sends the error and consumes the ingestion response.

### Key Flows

- F1. Send the first error
  - **Trigger:** The existing Node.js application captures an exception.
  - **Actors:** A1, A2, A3.
  - **Steps:** The operator starts Bloodtrail with the project configured. The developer replaces the DSN. The SDK sends the envelope, then Bloodtrail checks the project and the request, stores the error, and acknowledges acceptance in that order.
  - **Covered by:** R1-R6.

```mermaid
flowchart LR
    A[Existing Node.js app] -->|Sentry SDK sends error envelope| B[Bloodtrail HTTP ingestion]
    B -->|Save for matching project| C[SQLite]
    C -->|Write succeeds| D[Acknowledge acceptance]
```

### Acceptance Examples

- AE1. DSN-only submission survives a restart.
  - **Covers:** R1, R2, R5, R6.
  - **Given:** A running Bloodtrail instance with a preconfigured project and a Node.js application already set up with the official Sentry SDK.
  - **When:** The test changes only the DSN, triggers a known exception with a stack trace, observes acceptance, and restarts Bloodtrail with the same database.
  - **Then:** The test finds the event ID, exception, and stack trace under the matching project in SQLite after restart.
- AE2. Bad requests do not create event records.
  - **Covers:** R3, R4.
  - **Given:** A running HTTP service with a preconfigured project and a known event count.
  - **When:** Separate requests use an unknown project, use a key that does not match a known project, or send a malformed error envelope to a valid project.
  - **Then:** The service rejects each request and the event count does not change.
- AE3. A failed write does not appear successful to the sender.
  - **Covers:** R6.
  - **Given:** A valid error request for a configured project and a SQLite store that cannot complete the write.
  - **When:** Bloodtrail receives the request.
  - **Then:** The sender does not receive a success response.

### Scope Boundaries

- Compatibility covers the tested Node.js error-envelope path only. Browser SDKs, other SDKs, the legacy store endpoint, traces, and attachments are outside this milestone.
- No email/password authentication, first-user onboarding, UI-based project creation, or Tailwind CSS UI.
- No issue grouping or issue browsing. The test verifies storage directly.

<!-- ce-section: work-relationships -->
### How This Work Fits Together

This plan covers DSN error ingestion. The surrounding milestones are context, not a committed roadmap.

- **First-run setup** can replace the preconfigured project with an operator flow to create the first account, sign in, create a project, and copy its DSN.
- **Error viewer** can use sample events while ingestion is under development. It can later use stored events to show issues, stack traces, and last-seen times in the Tailwind CSS UI.

### Outstanding Questions

None. The Planning Contract resolves the deferred SDK and configuration decisions.

### Sources

- [Sentry SDK development documentation](https://develop.sentry.dev/sdk/): protocol reference for the supported error envelope, not a commitment to full SDK compatibility.

## Planning Contract

- KTD1. Use Blood 0.0.30 and its `http` and `bsqlite` packages, with only the required dependency grants. A scratch build served a real HTTP request and wrote a parameterized row that system SQLite could read.
- KTD2. Configure one project with `BLOODTRAIL_PROJECT_ID`, `BLOODTRAIL_PUBLIC_KEY`, and `BLOODTRAIL_DB`; default `BLOODTRAIL_PORT` to `8080`. Bind to loopback and leave TLS termination and public exposure to the operator's reverse proxy.
- KTD3. Accept `POST /api/{project_id}/envelope/` and the `sentry_key` query parameter used by `@sentry/node` 11.30.0. Reject duplicate `sentry_key` parameters, malformed envelopes, and missing or inconsistent event IDs. A public DSN key routes writes; it does not authenticate user accounts or protect a public endpoint from abuse.
- KTD4. Bound request and decoded sizes. Accept the envelope framing and encodings needed by the pinned SDK. Validate the JSON before writing, then store the event JSON with its project and event ID in a parameterized SQLite insert. Return an HTTP success status only after storage succeeds or when an identical event already exists.
  Return a conflict if the project and event ID already identify a different payload.

## Implementation Units

### U1. Start the Blood HTTP service and open storage

- **Covers R1, R5, R6.** Update `package.blood` and `main.blood`. Put storage in `storage.blood`; initialize an events table before listening and keep writes separate from HTTP handling.
- **Verification:** Build with the pinned Blood release. Check that missing configuration or an unusable database prevents startup.

### U2. Validate and accept SDK error envelopes

- **Covers R2-R6.** Put envelope decoding and validation in `envelope.blood`. Wire the ingestion route to validate the project and DSN key, decode the event, and write it before acknowledging it.
- **Verification:** Test valid framing and negative cases, including malformed or truncated JSON and wrong project keys. Confirm that an unavailable SQLite store returns a failure response.

### U3. Document and test the live SDK path

- **Covers R1-R6.** Add a headless integration fixture in `test/e2e/` with an exact `@sentry/node` version. Update `README.md` with startup variables, a sample DSN, scope limits, and commands for the live test.
- **Verification:** Start the compiled app on loopback against a temporary database. Capture a real exception with the SDK from a process that receives its DSN through the environment. Restart and query the database with `sqlite3` to verify the stored ID, exception, and stack. Verify that rejected requests do not add rows.

## Verification Contract

- Run `blood check`, `blood lint`, `blood test`, and the live Node.js SDK test. The live test must exercise the compiled service across HTTP and inspect SQLite after restart.
- The test creates an isolated database and stops all child processes on exit. Do not use a production DSN or database.

## Definition of Done

- The live fixture demonstrates AE1, AE2, and AE3. Scope exclusions remain unchanged.
- The project README explains how to start the service, use the DSN, and run the verification commands.
