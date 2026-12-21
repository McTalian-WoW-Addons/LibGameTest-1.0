# LibGameTest-1.0
An in-game test runner, a results store that survives a `/reload` and keeps a short history, a tagged step runner that ends with a reload button, a results window, a wait-for-items helper and a stack of debug buttons for WoW addons. It lets an addon check itself on every game client and lets a tool outside the game read the outcome from the SavedVariables file.

## Commands
- `make test` — run the busted specs in `spec/`

## Conventions
- Bump `MINOR` in `LibGameTest-1.0.lua` when shipped behavior changes.
- No `local addonName, ns = ...` header and no `L` locale table; strings are the library's own.
- Specs load the file with `loadfile` and live in `spec/` as `*_spec.lua`.
Full list: `docs/agent/conventions.md`.

## Docs
- README.md — API reference for each piece and how to embed the library
- docs/agent/conventions.md — verified rules; read before editing the library
