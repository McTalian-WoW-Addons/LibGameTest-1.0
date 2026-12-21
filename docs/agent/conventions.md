# Conventions

LibGameTest-1.0 is a library, not an addon. It differs from an addon repo in three ways: no namespace header, no locale table, no toc.

## Structure

- `LibGameTest-1.0/` holds `LibGameTest-1.0.lua` and `lib.xml`; `lib.xml` loads the Lua file.
- Embedders load it through their own include chain; the file registers with `LibStub:NewLibrary("LibGameTest-1.0", MINOR)` and returns early when that version or newer is loaded. Bump `MINOR` when shipped behavior changes: each feat PR so far did, and `NewLibrary` returns nil on an equal or older `MINOR`, so an unbumped change never loads over an installed copy.
- Without `LibStub` the file builds a plain table, so specs load it with `loadfile` (`assert(loadfile("LibGameTest-1.0/LibGameTest-1.0.lua"))()`).

## WoW API

- Guard `GetBuildInfo`, `BackdropTemplateMixin` and `C_Timer` before use; the guarded and unguarded sites are listed under Flavor guards.

## Strings

- The library has no locale table (`L`); its strings are its own.

## Module style

- No `local addonName, ns = ...` header and no `L` locale table; strings in the library are its own.
- No print or logging convention beyond the library's own output hooks (`printLine` / `printHeader` options on `NewVerify`).

## Flavor guards

- Rule: guard any API that is missing on a declared flavor (classic_era, tbc_anniversary, mop_classic, retail, forever per `.claude/repo.json`). Loading on every declared flavor is not verified.
- Guarded today: `GetBuildInfo` (`LibGameTest-1.0.lua:315`, in the store's metadata code), `BackdropTemplateMixin` (`:913`), `C_Timer` only in `Window:_scheduleRefresh` (`:1719`).
- Not guarded per flavor today: `C_Timer.After` in the verify code (`:887`, `:994`, `:1029`, `:1048`), plus any other client API the file calls without a check.

## Testing

- busted specs live in `spec/`, named `*_spec.lua` (`.busted`).
- Run them with `make test` (needs busted in `~/.luarocks/bin`).
- CI runs `busted` on Lua 5.4.4.

## Packaging

- `.pkgmeta` packages `LibGameTest-1.0` and ignores `spec`, `Makefile`, `README.md`, `.busted`, the rockspec, `.github`, `docs`, `.claude` and `CLAUDE.md`.
