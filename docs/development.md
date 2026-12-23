# Development

## Layout

| Path | What it is |
| --- | --- |
| `packages/game_config` | One typed key table, packs, validated user file. Shared by every game. |
| `packages/cards` | Cards and shuffling, shared by every game. |
| `packages/game_room` | Shared by every game: join, tokens, HTTP and MCP server, client, common settings. |
| `packages/table_kit` | Shared by every app: themes and their editor, cards, chips, avatars, lobby, results, settings, joining. |
| `packages/table_sound` | Plays short sounds. Recordings by Kenney (CC0) and generated ones; see its `assets/LICENSE.txt`. |
| `packages/poker_core` | Rules: pure, immutable, no I/O. Four variants, three betting structures. |
| `packages/poker_ai` | Solver, win odds, range model, CPU brains. |
| `packages/poker_room` | The poker table, its own actions and settings. |
| `packages/figgie_*`, `apps/figgie` | Figgie, built the same way. See `apps/figgie/README.md`. |
| `fdroid`, `apps/*/fastlane` | What the F-Droid listings are built from. |
| `packages/pool_core`, `pool_ai`, `pool_room`, `apps/pool` | Pool, built the same way: physics and rules, CPU players, the table, the app. |
| `apps/poker` | The app. Draws from `TableState` alone, so local and remote tables look the same. |

## Rules of the codebase

- **A default lives in one place:** `packages/*_room/lib/src/settings.dart` and
  `game_room/lib/src/shared_keys.dart`. The settings screen, JSON
  schema, API and MCP tools are generated from it. Add a key there and it appears everywhere.
- **Players only ever get a `HandView`.** Hidden cards never leave `Table`. Keep it that way.
- **Outside access is one list:** `game_room/lib/src/actions.dart` plus each game's own actions. HTTP and MCP are projections of it.
- **Every analysis states its method and measured error.** Never present an estimate as a solution.
- **Looks come from theme files** (`packages/table_kit/assets/themes/*.json`). No colours in widgets.

## Before and after a game

- **Lobby** (`table_kit/lib/src/lobby.dart`): the table exists but has not started. Chairs hold a CPU, someone sharing
  the device, or a guest. `GameShell` is what a new game implements to get the home, lobby, chairs and balance.
- **Made-up players:** names, avatars, chips and CPU settings all come from one saved number (`crew`) and `Dice`, which
  gives the same results on every device. Anything set by hand wins over anything made up.
- **Looks travel as short codes** (`robot.42.2A7A47`, `blocks.C2402F.F7F3EA.spade`). Whatever arrives from another
  device is parsed as untrusted, and falls back to a made-up look.
- **Balance and results** (`game_room/lib/src/ledger.dart`): one line per hand, appended. A crash loses nothing.

- **Presets** (`table_kit/lib/src/presets.dart`): rules and sounds can be saved under a name and shared as text.
- **Sounds:** events and sets are data in `game_room/lib/src/sounds.dart`. A game lists its events in its `settings.dart`.
- **Looking back:** `poker_room/lib/src/replay.dart` rebuilds a hand from its log; `figgie_room/lib/src/report.dart`
  replays a round through the real rules. Both keep only what the viewer was allowed to see.
- **Rulebooks and tutorials** are data (`Chapter`, `Lesson`) drawn by `table_kit`. Tutorial tasks run on the real rules.
- **Figgie markets:** a CPU keeps one bid and one offer standing (`cpu.quotes`), or one of them ends up making every
  price. `packages/figgie_room/bin/quotes.dart` measures it.
- **Figgie card numbers** are for show. They are drawn so that they reveal nothing about suit lengths; tests check it.

## Agents

Open a chair in the app, or run `just table`. Then `POST /api/<action>` or MCP at `/mcp`:
`info`, `join` (room code, returns a token), `state` (long-polls with `after` and `wait_ms`), `act`, `study`,
`history`, `settings`, `leave`. Host actions need the host key and the `agents.admin` setting, which only the app can
turn on. Traffic is plain HTTP: play on a network you trust.

## Pool

- **Physics** (`pool_core/lib/src/physics.dart`): metres and seconds. Each ball has a velocity and a spin (`wx`, `wy` roll it, `wz` is
  side spin). The cloth slides then rolls it, balls swap speed along the line between them, and cushions give back less speed the
  harder they are hit, and grip side spin. Steps shrink as balls speed up so nothing passes through anything. The constants are in
  `Cloth` and are fixed, so a shot plays the same everywhere. `dart run bin/bench.dart` times it: a break takes about a millisecond.
- **Rules** (`game.dart`): eight ball, nine ball and free play, one `PoolGame` the table owns. `shoot` plays the stroke and judges it.
- **CPU players** (`pool_ai`): they try shots out on a copy of the game, so they obey the rules they are judged by. A level is a `Skill`:
  aim and power error, shots weighed, position play, spin, safety, mistakes. `dart run bin/arena.dart` plays levels against each other.
- **Looks** (`pool_room/lib/src/look.dart`): cues, tables and sets of balls are short text codes, so a cue travels with its seat and a look can
  be shared in a message. Nothing there changes how the game plays. The painters are in `apps/pool/lib/paint`.
- **Playback**: the table decides each shot and sends the shot with the balls as they were; every screen plays it again with the same
  code. Sounds come from the replay's events.
- `tool/make_pool_sounds.py` makes the sounds, and `tool/make_pool_icons.sh` the icons.

## Solver

| Spot | Automatic method |
| --- | --- |
| Two players, river or turn | Exact solver, to a measured error |
| Two players, flop or before it | Exact solver for this street; later betting is left out |
| Three or more players, any Omaha | Monte Carlo CFR (self-play) |

The exact solver runs DCFR, Linear CFR, CFR+, PCFR+, DCFR+, PDCFR+, CFR, Hedge or fictitious play, and can exploit an
opponent's habits. Tree search (Smooth UCT), rollouts and win odds can be picked for any spot. Answers from sampling
are estimates and are labelled so. Ranges are a model of what the betting usually means (`beliefs.dart`).

Time to solve to 0.5% of the pot (`packages/poker_ai/bin/bench.dart`):

| Spot | Pixel 10 Pro, 1 core | 4 cores | M-series Mac, 1 core | 4 cores |
| --- | --- | --- | --- | --- |
| River | 0.17 s | | 0.03 s | |
| Turn, one bet size | 2.1 s | 2.9 s | 2.4 s | 0.6 s |
| Turn, full sizes | 12.9 s | 10.1 s | 13.5 s | 4.2 s |
| Flop estimate | 1.1 s | 2.2 s | 1.1 s | 0.6 s |

More cores slow a phone down, so there the exact solver uses one.

## Charts

The study button opens four tabs: this spot, preflop charts, the solver's whole range, and what beats what.

Preflop charts are read from `apps/poker/assets/charts/preflop.json`. None ship with the source, because the ones used
in development are not ours to publish. Without the file the app says it comes without charts and everything else works.

Hand shares come from `packages/poker_ai/bin/gen_hand_odds.dart`: hold'em and short deck count every deal, Omaha is
24 million random ones.

## Releases

Each app has its own version, tags and store listing; both build from this repo.

    just release poker 0.2.0 "What changed"          # tests, builds, commits and tags; pushes nothing
    tool/public_tree.sh poker-v0.2.0 DIR REPO_URL    # the source as it can be made public

The second leaves out the preflop charts.

## Table talk

What CPUs say is in `packages/game_room/lib/src/banter.dart`, one list for each thing that can happen.
`table_talk.dart` picks lines with seeded dice. Add a line there and nowhere else.
