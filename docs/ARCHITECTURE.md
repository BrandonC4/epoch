# Architecture

epoch is a Flutter client over a server-authoritative PostgreSQL simulation.

```
Flutter (iOS, Android)
  features/*  ->  repositories  ->  Supabase RPC (HTTPS, JWT)
                                        |
PostgreSQL   public.*   tables (read-only to clients, RLS) + RPC entry points
             sim.*      reconciliation, ledger, authorisation helpers (not exposed)
```

## Boundaries

| Boundary | Rule |
|---|---|
| Writes | Clients hold no INSERT, UPDATE or DELETE grant on any table. Every change goes through a `public` RPC. |
| Reads | Tables are RLS-protected. Private state (stocks, orders, ledger, notifications) is visible to its owner only. |
| Internals | `sim` is not in the exposed API schemas, and `anon`/`authenticated` have no USAGE on it. |
| Time | Only the database clock counts. No RPC accepts a timestamp, balance or rate. |
| Economy | Each command: lock civilization row -> reconcile -> validate -> post ledger -> mutate, in one transaction. |
| Retries | Economic and publishing commands take an idempotency key; a replay returns the original response. |

## Client

- `lib/core`: configuration, theme tokens, shared widgets, formatting, error mapping.
- `lib/features/<name>`: models, repository, controllers and screens for one feature.
- Riverpod holds state. GoRouter's redirect sends a session to registration, onboarding or the
  five-tab shell according to what the server says exists.
- Counters are extrapolated from the last snapshot (`amount + rate x elapsed`, clamped to storage).
  They are display only. The client refetches when the snapshot's `next_change_at` passes.

## Realtime

Phase I uses request/response only. Nothing in it needs sub-second delivery, so Ably is not yet a
dependency. It arrives in Phase II with messaging: Postgres stays the durable store, and Ably carries
"something changed" events with short-lived tokens issued by an Edge Function.

## Cost

There is no per-player background work. State advances only when somebody opens or acts on it, so an
idle player costs only storage. No scheduled job is required in Phase I.

## Decisions

| Decision | Reason |
|---|---|
| Energy is a power balance, not a stock | A deficit is an immediate, legible constraint. Storing it would add a counter without adding a choice. |
| Personal and civilization credits are separate ledgers | The specification requires the separation, and later residency depends on it. |
| One facility row per type, with a level | Keeps reconciliation at a fixed small cost and the interface readable. |
| Era advancement is a player action | It is a decision and a recorded moment, not a side effect of a timer. |
| Email codes, not links | Works without deep links, on another device, and in the simulator. |
| Avatars and emblems are procedural in Phase I | Image upload needs a media moderation pipeline first. |

## Open questions and risks

- **Balance** is modelled with an automated player, not real ones. Every number is data, so it can be
  tuned without an app release.
- **Moderation** has reporting, blocking, a term filter and moderator RPCs. A staffed review process and
  a moderator interface are needed before public launch.
- **Push** needs APNs and FCM credentials. Phase I schedules completion alerts on the device instead.
- **Sign in with Apple / Google** needs developer-account configuration.
- **Alternate accounts** matter once players can trade. Phase I has no player-to-player transfer.
- **Deleted founders**: the civilization persists as a dormant public record, with the founder and
  declaration removed.
