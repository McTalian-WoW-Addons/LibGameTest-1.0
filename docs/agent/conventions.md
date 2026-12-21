# Conventions

LibGameTest-1.0 is a library, not an addon. It differs from an addon repo in three ways: no namespace header, no locale table, no toc.

## Structure

- `LibGameTest-1.0/` holds `LibGameTest-1.0.lua` and `lib.xml`; `lib.xml` loads the Lua file.
- Embedders load it through their own include chain; the file registers with `LibStub:NewLibrary("LibGameTest-1.0", MINOR)` and returns early when that version or newer is loaded. Bump `MINOR` when shipped behavior changes.
- Without `LibStub` the file builds a plain table, so specs load it with `dofile`.

## Module style

- No `local addonName, ns = ...` header and no `L` locale table; strings in the library are its own.
- No print or logging convention beyond the library's own output hooks (`printLine` / `printHeader` options on `NewVerify`).

## Flavor guards

- The library loads on every flavor in `.claude/repo.json` (classic_era, tbc_anniversary, mop_classic, retail, forever).
- Globals that do not exist everywhere are tested before use: `GetBuildInfo`, `BackdropTemplateMixin`, `C_Timer` (at load time).

## Testing

- busted specs live in `spec/`, named `*_spec.lua` (`.busted`).
- Run them with `make test` (needs busted in `~/.luarocks/bin`).
- CI runs `busted` on Lua 5.4.4.

## Packaging

- `.pkgmeta` packages `LibGameTest-1.0` and ignores `spec`, `Makefile`, `README.md`, `.busted`, the rockspec, `.github`, `docs` and `.claude`.
