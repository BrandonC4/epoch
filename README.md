<div align="center">

<img src="docs/images/icon.png" width="112" alt="Epoch app icon: a planet">

# Epoch

**One universe. Millions of possibilities.**

Found a civilization on a planet of your own. It keeps growing while you are away.

![Flutter](https://img.shields.io/badge/Flutter-3.50-1C2225?logo=flutter&logoColor=92B4A5)
![Supabase](https://img.shields.io/badge/Supabase-Postgres-1C2225?logo=supabase&logoColor=92B4A5)
![Platform](https://img.shields.io/badge/platform-iOS-1C2225?logo=apple&logoColor=E2E0D6)
![Status](https://img.shields.io/badge/status-in%20development-C6A574)

</div>

<br>

<p align="center">
  <img src="docs/images/home.png" width="31%" alt="Home: treasury, construction, research and resources">
  &nbsp;
  <img src="docs/images/signal.png" width="31%" alt="Signal: the social feed, with a repost and a quoted post">
  &nbsp;
  <img src="docs/images/identity.png" width="31%" alt="A player's profile, with their planet as the cover">
</p>

Epoch is a social network set inside a persistent simulation. Each player founds and runs one
civilization, and Signal is where they talk about it. There is no combat, no pay-to-win and no streak to
keep up.

## What you can do

- **Found a civilization.** Survey a procedurally generated planet, then choose a name, an emblem and a declaration.
- **Build and research.** Balance power, workforce, storage and upkeep, and work through a technology tree across eras.
- **Leave and come back.** Production, construction and population carry on, and Home tells you what happened.
- **Talk on Signal.** Post, reply, repost, quote, like, save and follow. Search opens on what is active now.
- **Explore the universe.** Every civilization sits on one shared star chart.
- **Check the books.** Every credit you or your civilization earns or spends is in an append-only ledger.

<p align="center">
  <img src="docs/images/research.png" width="31%" alt="The technology dependency map">
  &nbsp;
  <img src="docs/images/universe.png" width="31%" alt="The star chart, with nearby civilizations">
  &nbsp;
  <img src="docs/images/thread.png" width="31%" alt="A post with its replies and the reply bar">
</p>

<p align="center"><sub>Screenshots use demo accounts in a local database.</sub></p>

## How it works

```mermaid
flowchart LR
  A["Flutter app<br/>Riverpod, GoRouter"] -- "RPC over HTTPS" --> B["public<br/>entry points, row-level security"]
  B --> C["sim<br/>simulation and ledger, not exposed"]
  C --> D[("PostgreSQL")]
```

- **The server decides.** The app has no write access to any table, and no request accepts a balance, rate or time from the client.
- **No background jobs.** A civilization is brought up to date from its last timestamp when someone opens or acts on it, so an idle player costs only storage.
- **Safe retries.** Repeating a command after a dropped connection returns the first result instead of charging twice.
- **People are real.** Simulated population is always labelled and never appears as a user.

Read more in [Architecture](docs/ARCHITECTURE.md), [Simulation model](docs/SIMULATION.md) and the [Roadmap](docs/ROADMAP.md).

## Run it locally

You need Flutter 3.50, Xcode, Docker and the [Supabase CLI](https://supabase.com/docs/guides/cli).
Nothing here uses a cloud project.

1. Start the backend:

   ```bash
   supabase start -x studio,realtime,storage-api,imgproxy,edge-runtime,logflare,vector,supavisor,postgres-meta
   ```

2. Run the app on a booted iOS simulator:

   ```bash
   flutter run --dart-define-from-file=env/local.json
   ```

3. Register with any address. The six-digit code arrives in the local inbox at <http://127.0.0.1:54624>.

<details>
<summary><strong>Other environments</strong></summary>
<br>

`env/local.json` holds only the local stack's address and publishable key. For another environment, copy
`env/example.json` to `env/<name>.json`; git ignores those files. Never put a service-role key there.

</details>

## Tests

| Command | Covers |
| --- | --- |
| `flutter analyze` | static analysis |
| `flutter test` | formatting, extrapolation, screens, large text |
| `supabase test db` | simulation, economy, permissions, moderation, deletion |
| `./tool/concurrency_test.sh` | duplicate and simultaneous commands |
| `./tool/e2e.sh <simulator id>` | the whole first session, registration to account deletion |
| `tool/pacing.sql` (run with psql) | how long an attentive player takes to reach each era |

Add `--pictures` to the end-to-end run to save every screen to `build/screens`.

## Project layout

```
lib/core          theme, shared widgets, formatting, API access
lib/features      one folder per feature: civilization, signal, universe, exchange, identity, ...
supabase          migrations, email templates and database tests
integration_test  the end-to-end journey
docs              architecture, simulation model, roadmap
```

## Status

Phase I (Genesis) runs on iOS in the simulator. The Android project is configured but has not been built yet.

Still needed before a release: signing, a hosted Supabase project, an email provider, a blocked-term list
(`sim.blocked_terms` ships empty) and a moderator interface. Until then, staff can handle reports through
the `mod_queue` and `mod_resolve` functions.
