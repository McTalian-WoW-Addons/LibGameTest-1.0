# LibGameTest-1.0

An in-game test runner, a results store that survives a `/reload` and keeps a short history, a tagged step runner that ends with a reload button, a results window, a wait-for-items helper and a stack of debug buttons for WoW addons. It lets an addon check itself on every game client and lets a tool outside the game read the outcome from the SavedVariables file.

Works through LibStub. The runner and the results store are plain Lua and are covered by busted specs in `spec/`.

## What it gives you

| Piece | What it does |
| --- | --- |
| `NewRunner(suiteName, opts)` | Sections, `assertEqual`, `runTestSafely`, and `displayResults`, which prints the dots and counts, hands the outcome to a recorder, then raises an error listing every failure. |
| `NewResultsStore({ root, addonVersion })` | Keeps each suite's counts, failed assertions and diagnostic lines in a table that is saved with the addon, in the fixed shape below, plus the last few runs of each suite. |
| `NewVerify(store, opts)` | Register tagged steps once, run them by words from one slash command, save which ran, which were skipped and why, and offer a reload button when the run ends. See [Verify](#verify). |
| `NewResultsWindow(store, opts)` | A window with a list of suites (pass/fail marker and counts) and the selected suite's assertions grouped by section, with failure details, notes and earlier runs. It updates during a run, follows the suite that started, and shows a progress bar against the previous run's assertion count. **Run** runs the selected suite; **Copy text** shows the results as plain text for a bug report. |
| `WhenItemsLoaded(items, callback, opts)` | Waits until a list of items has loaded (or a timeout), plus a short pause for tooltips, then runs `callback(loaded, total)`. Items the client has never cached have no info or tooltip until they load. |
| `NewDebugButtons(specs, opts)` | A stack of buttons in the middle of the screen that run your checks from a click, so nothing has to be typed into chat. **Reload UI** is always the last button. The buttons appear after a `/reload` and hide when the character moves. |

## Embedding

Add it to your `.pkgmeta` (the `Libs/` paths are examples):

```yml
externals:
  Libs/LibStub: https://repos.wowace.com/wow/ace3/trunk/LibStub
  Libs/LibGameTest-1.0: https://github.com/McTalian-WoW-Addons/LibGameTest-1.0/LibGameTest-1.0
```

Include it from an XML file. Tests belong in alpha builds only, so wrap the include and the files that use it in the packager's alpha markers:

```xml
<!--@alpha@-->
<Include file="Libs\LibGameTest-1.0\lib.xml"/>
<Script file="GameTesting\SmokeTest.lua"/>
<!--@end-alpha@-->
```

## Example

```lua
local LibGameTest = LibStub("LibGameTest-1.0")

local store = LibGameTest:NewResultsStore({
	-- nil until the saved variables are loaded
	root = function()
		if not MyAddonDB then
			return nil
		end
		MyAddonDB.global.testResults = MyAddonDB.global.testResults or {}
		return MyAddonDB.global.testResults
	end,
	addonVersion = "@project-version@",
})

local runner = LibGameTest:NewRunner("Smoke Test", store:RunnerOptions())

function MyAddon:SmokeTest()
	runner:reset()
	store:Begin("Smoke Test")
	runner:section("Globals")
	runner:assertEqual(type(C_Item.GetItemInfo), "function", "C_Item.GetItemInfo exists")
	runner:displayResults()
end

local buttons = LibGameTest:NewDebugButtons({
	{ "Smoke", function() MyAddon:SmokeTest() end },
	{ "Integration", function() MyAddon:IntegrationTest() end },
})
SLASH_MYADDONDEBUG1 = "/myaddondebug"
SlashCmdList.MYADDONDEBUG = function() buttons:Toggle() end

local window = LibGameTest:NewResultsWindow(store, {
	title = "MyAddon tests",
	run = {
		["Smoke Test"] = function() MyAddon:SmokeTest() end,
		-- a suite produced by another suite's run
		["Smoke Test: Items"] = "Smoke Test",
	},
})
SLASH_MYADDONRESULTS1 = "/myaddonresults"
SlashCmdList.MYADDONRESULTS = function() window:Toggle() end
```

A check that needs real items waits for them first:

```lua
LibGameTest:WhenItemsLoaded({ 6948, "item:25" }, function(loaded, total)
	-- run the assertions that read item info or tooltips
end)
```

## Verify

`NewVerify` is one command that checks a build on a client: register steps once, then pick them by tag.

```lua
local LibGameTest = LibStub("LibGameTest-1.0")
-- `store` is the results store from the example above
local verify = LibGameTest:NewVerify(store, { suite = "Verify" })

verify:Step({
	name = "Globals",
	tags = { "core" },
	run = function(ctx)
		ctx:check(type(C_Item.GetItemInfo), "function", "Globals: C_Item.GetItemInfo exists")
		if not C_Bank then
			ctx:skip("Globals: bank API", "this client has no C_Bank")
		end
	end,
})

verify:Step({
	name = "Rows",
	tags = { "rows", "recent" },
	async = true,
	timeout = 10,
	run = function(ctx)
		ctx.undo:set(MyAddonDB.profile, "rowLimit", 1) -- put back after the step
		MyAddon:ShowTestRow()
		C_Timer.After(2, function()
			ctx:isTrue(MyAddon.row:IsShown(), "Rows: a test row is shown")
			ctx:done()
		end)
	end,
})

SLASH_MYADDONVERIFY1 = "/myaddonverify"
SlashCmdList.MYADDONVERIFY = function(msg)
	verify:Run(msg)
end
```

| Words | Runs |
| --- | --- |
| none | Steps with a default tag (`core` or `recent`) |
| `rows money` | Steps with any of those tags, and only those |
| `all` | Every step |
| `list` | Nothing; prints each step with its tags |
| `noreload` | A flag, not a tag: no [reload prompt](#reload-prompt) at the end of the run. |

An unknown tag prints the known tags and runs nothing. `Run` returns `true` when a run started. A run that picks no step (no step has a default tag, or none is registered) saves a failed case, so it never reads as a pass.

| Option | Default | Effect |
| --- | --- | --- |
| `suite` | `"Verify"` | Name of the saved suite. |
| `defaultTags` | `{ "core", "recent" }` | Tags used when none are asked for. |
| `printLine` | `print` | Prints the step list, tag errors, dots, counts and the `noreload` line. |
| `printHeader` | `print` | Prints the suite name above the counts. |
| `createFrame` | `CreateFrame` | Builds the reload prompt's frames. |

| Step field | Default | Meaning |
| --- | --- | --- |
| `name` | required | Names the step; also the section its cases are grouped under. |
| `tags` | none | Words that pick the step. |
| `run(ctx)` | required | The checks. |
| `async` | `false` | The step lasts until `ctx:done()`, not until `run` returns. |
| `timeout` | `25` | Seconds an async step has to call `ctx:done()`. |

| `ctx` call | Effect |
| --- | --- |
| `ctx:check(actual, expected, name)` | Passes when the two are equal. |
| `ctx:isTrue(value, name)` | Passes when the value is neither `nil` nor `false`. |
| `ctx:skip(name, reason)` | Records a case this client cannot check; not a failure. |
| `ctx:note(text)` | Prints and saves a diagnostic line. |
| `ctx:done()` | Ends an async step. |
| `ctx.undo:set(tbl, key, value)` | Sets `tbl[key]` and puts the old value back after the step, even one that errors or times out. |

Name cases `Area: what`. A name used twice in one run keeps only the later case in `cases`.

Each step runs in `pcall`. A step that raises an error, or an async step that times out, adds a failed case and the run continues. An error inside a later callback of an async step is outside that `pcall`, so the step shows as timed out. After a step ends, calls on its `ctx` do nothing.

`store:Format` and the results window show how many cases were skipped and why. A run that only skipped is marked skipped rather than passed. An earlier run in `history` keeps the number as `skipCount`.

Besides the usual fields, the saved suite holds `selection`:

```lua
selection = {
	words = { "rows", "noreload" },  -- what was typed, lowercased
	tags = { "rows" },               -- tags that picked the steps; empty for `all`
	ran = { "Rows" },                -- steps started
	notRun = { "Globals" },          -- steps the words did not pick
	skipped = { { name = "Globals: bank API", reason = "this client has no C_Bank" } },
	errored = { { name = "step name", error = "message" } },
	timedOut = { "step name" },
}
```

A note, `Verify ran X of Y steps`, is added when the run ends. A run that never ends stays marked running, and the last name in `ran` is the step it reached.

### Reload prompt

The game writes SavedVariables only on `/reload` or logout, and addon code may call `ReloadUI` only from a click. So when a run ends, the library shows a small frame in the middle of the screen, above the results window:

| Part | Effect |
| --- | --- |
| Text | `Verify finished: X of Y steps. Click Reload to save results.` |
| **Reload** | Reloads the interface. |
| Close | Hides the frame without reloading. |

With `noreload` there is no frame; the run prints `Results save on the next /reload.` instead. The library has one such frame, built the first time it is needed. Starting any run, from any `NewVerify`, hides it, so **Reload** is not left on screen to cut that run off. It is not a `StaticPopup`, which taints on gamepad.

## Saved results

`store` writes one entry per suite at `root()[suite]`:

```lua
{
	successes = 12,                      -- after Record (a runner finished)
	failures = 0,
	failed = { "name: expected X, got Y" },
	notes = { "a diagnostic line" },     -- from Note / Emitter
	cases = {                            -- every assertion, in run order
		{ section = "Globals", name = "C_Item.GetItemInfo exists", ok = true },
		{ section = "Items", name = "name", ok = false, detail = "expected X, got Y" },
		{ section = "Items", name = "Items: quest", skip = "no quest item here" }, -- no ok
	},
	running = true,                      -- from Begin until Record; left set if the run stopped
	time = "2026-11-28 09:40:30",
	addonVersion = "v1.2.3",
	interface = 11509,
	build = "70576",
	timestamp = 1795858830,              -- seconds, for history pruning
	history = { ... },                   -- earlier runs, newest first
}
```

`Begin` moves the previous run into `history`. Each history item has the same fields except `history` and `cases` (it keeps `caseCount`), and keeps only its first `historyNotes` note lines. `history` is absent until a suite has run twice.

| Store option | Default | Effect |
| --- | --- | --- |
| `maxHistory` | `10` | Earlier runs kept per suite. `0` keeps none. |
| `maxHistoryAge` | none | Seconds; earlier runs older than this are dropped on `Begin`. |
| `historyNotes` | `20` | Note lines an earlier run keeps. |
| `maxNotes` | `200` | Note lines the latest run keeps. |
| `maxCases` | `500` | Assertions the latest run lists in `cases`. |

A runner made with `store:RunnerOptions()` fills `cases` as it goes. `store:Suites()`, `store:Get(suite)`, `store:IsRunning(suite)`, `store:Expected(suite)` and `store:Format(opts)` read the store; `Format` returns the text the window shows (`plain = true` strips color codes and links).

A suite that only records notes has no `successes` or `failures`. A suite counts as running from `Begin` until `Record`, so a note-only suite must end another way, or the window shows it as running and, after a reload, as did not finish:

| Note-only suite | Call |
| --- | --- |
| Finishes before `Begin`'s caller returns | `store:Begin(suite, { notesOnly = true })`: never counts as running |
| Finishes later (a timer, items loading) | `store:Begin(suite)`, then `store:Finish(suite)` when done: shows as running until then |

Both end as "Notes only" in the window. The game writes SavedVariables only on `/reload` or logout, which is why the debug buttons end with **Reload UI**.

Reading the results from outside the game, across every installed flavor, is done by `deck.py` in the [wow-addon-agent-tools](https://github.com/McTalian-WoW-Addons/wow-addon-agent-tools) plugin (`deck.py matrix`).

## Development

```bash
luarocks install busted
make test
```

## License

MIT
