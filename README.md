# LibGameTest-1.0

An in-game test runner, a results store that survives a `/reload`, a wait-for-items helper and a stack of debug buttons for WoW addons. It lets an addon check itself on every game client and lets a tool outside the game read the outcome from the SavedVariables file.

Works through LibStub. The runner and the results store are plain Lua and are covered by busted specs in `spec/`.

## What it gives you

| Piece | What it does |
| --- | --- |
| `NewRunner(suiteName, opts)` | Sections, `assertEqual`, `runTestSafely`, and `displayResults`, which prints the dots and counts, hands the outcome to a recorder, then raises an error listing every failure. |
| `NewResultsStore({ root, addonVersion })` | Keeps each suite's counts, failed assertions and diagnostic lines in a table that is saved with the addon, in the fixed shape below. |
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
```

A check that needs real items waits for them first:

```lua
LibGameTest:WhenItemsLoaded({ 6948, "item:25" }, function(loaded, total)
	-- run the assertions that read item info or tooltips
end)
```

## Saved results

`store` writes one entry per suite at `root()[suite]`:

```lua
{
	successes = 12,                      -- after Record (a runner finished)
	failures = 0,
	failed = { "name: expected X, got Y" },
	notes = { "a diagnostic line" },     -- from Note / Emitter
	time = "2026-11-28 09:40:30",
	addonVersion = "v1.2.3",
	interface = 11509,
	build = "70576",
}
```

A suite that only records notes has no `successes` or `failures`. The game writes SavedVariables only on `/reload` or logout, which is why the debug buttons end with **Reload UI**.

Reading the results from outside the game, across every installed flavor, is done by `deck.py` in the [wow-addon-agent-tools](https://github.com/McTalian-WoW-Addons/wow-addon-agent-tools) plugin (`deck.py matrix`).

## Development

```bash
luarocks install busted
make test
```

## License

MIT
