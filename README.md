# epoch

A persistent social universe. Found a civilization on a planet of your own; it keeps growing while you
are away. Flutter client, Supabase backend, server-authoritative simulation.

- [Architecture, security and open risks](docs/ARCHITECTURE.md)
- [Simulation model and balance](docs/SIMULATION.md)
- [Roadmap](docs/ROADMAP.md)

## Run it locally

You need Flutter 3.50, Xcode, Docker and the Supabase CLI. Nothing here uses a cloud project.

Start the backend (API on port 54621, mail inbox on 54624):

```bash
supabase start -x studio,realtime,storage-api,imgproxy,edge-runtime,logflare,vector,supavisor,postgres-meta
```

Run the app on a booted iOS simulator:

```bash
flutter run --dart-define-from-file=env/local.json
```

Registration emails a six-digit code. Locally, read it at http://127.0.0.1:54624.

`env/local.json` holds only the local stack's address and publishable key. For another environment, copy
`env/example.json` to `env/<name>.json`; those files are ignored by git. Never put a service-role key there.

## Check it

| Command | Covers |
| --- | --- |
| `flutter analyze` | static analysis |
| `flutter test` | formatting, extrapolation, screens, large text |
| `supabase test db` | simulation, economy, permissions, moderation, deletion |
| `./tool/concurrency_test.sh` | duplicate and simultaneous commands |
| `./tool/e2e.sh <simulator id>` | the whole first session, registration to account deletion |
| `tool/pacing.sql` (run with psql) | how long an attentive player takes to reach each era |

`./tool/e2e.sh <simulator id> --pictures` also saves every screen to `build/screens`.

## Status

Phase I (Genesis) runs on iOS. Android is configured but has not been built successfully or tested yet.
Before any release: signing (the Android release type still uses debug keys), a hosted Supabase project,
an email provider, a blocked-term list (`sim.blocked_terms` ships empty), and a moderator interface.
Reports can be handled today through the staff-only `mod_queue` and `mod_resolve` functions.
