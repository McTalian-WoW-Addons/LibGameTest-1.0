--- LibGameTest-1.0
--- An in-game test runner, a results store that survives a /reload, a wait-for-items helper
--- and a stack of debug buttons, for WoW addons that want to check themselves on every client.
---
--- The results store writes `testResults[suite]` in a fixed shape (see README) so a tool
--- outside the game can read the SavedVariables file after a reload and report a pass/fail
--- matrix per game flavor.
---
--- Works under LibStub and, for specs outside the game, as a plain `dofile`.

---@class LibGameTest
local lib

local MAJOR, MINOR = "LibGameTest-1.0", 1
if LibStub then
	lib = LibStub:NewLibrary(MAJOR, MINOR)
	if not lib then
		-- The library is already loaded at this version or newer.
		return
	end
else
	lib = {}
end

lib.MAJOR, lib.MINOR = MAJOR, MINOR

-- ── Runner ────────────────────────────────────────────────────────────────────

---@class LibGameTestRunner
---@field suiteName string
---@field tests table<string, {result: boolean, expected: any, actual: any, err: string?}>
---@field dotSummary string
---@field successCount number
---@field failureCount number
---@field currentSection string?
local Runner = {}
Runner.__index = Runner

---@class LibGameTestResult
---@field suite string
---@field successes number
---@field failures number
---@field failed string[] One "name: expected X, got Y" entry per failed assertion

--- Create a runner for one suite.
---@param suiteName string e.g. "Smoke Test"
---@param opts? {printHeader: fun(msg: string), printLine: fun(msg: string), raiseError: fun(msg: string), record: fun(result: LibGameTestResult)}
---@return LibGameTestRunner
function lib:NewRunner(suiteName, opts)
	opts = opts or {}
	local runner = setmetatable({}, Runner)
	runner.suiteName = suiteName
	runner.printHeader = opts.printHeader or print
	runner.printLine = opts.printLine or print
	runner.raiseError = opts.raiseError or error
	runner.record = opts.record
	runner:reset()
	return runner
end

function Runner:reset()
	self.tests = {}
	self.dotSummary = ""
	self.successCount = 0
	self.failureCount = 0
	self.currentSection = nil
end

--- Start a named section; the previous section's dots are printed first.
---@param name string
function Runner:section(name)
	if self.currentSection and #self.dotSummary > 0 then
		self.printLine(self.currentSection .. ": " .. self.dotSummary)
	end
	self.dotSummary = ""
	self.currentSection = name
end

--- Record an equality assertion.
---@param actual any
---@param expected any
---@param testName string
---@param err? string
function Runner:assertEqual(actual, expected, testName, err)
	local passed = actual == expected
	self.tests[testName] = { result = passed, expected = expected, actual = actual, err = err }
	if passed then
		self.dotSummary = self.dotSummary .. "|cff00ff00•|r"
		self.successCount = self.successCount + 1
	else
		self.dotSummary = self.dotSummary .. "|cffff0000x|r"
		self.failureCount = self.failureCount + 1
	end
end

--- Run a function inside pcall and record pass/fail; extra arguments go to the function.
---@param testFunction function
---@param testName string
function Runner:runTestSafely(testFunction, testName, ...)
	local success, err = pcall(testFunction, ...)
	self:assertEqual(success, true, testName, err)
end

--- Print the dots and counts, hand the outcome to the recorder, and raise an error
--- listing every failure. The recorder runs first so a failing run is still saved.
function Runner:displayResults()
	if self.currentSection and #self.dotSummary > 0 then
		self.printLine(self.currentSection .. ": " .. self.dotSummary)
		self.dotSummary = ""
	end

	self.printHeader(self.suiteName)
	if not self.currentSection and #self.dotSummary > 0 then
		self.printLine(self.dotSummary)
	end
	self.printLine("|cff00ff00Successes: " .. self.successCount .. "|r")
	if self.failureCount > 0 then
		self.printLine("|cffff0000Failures: " .. self.failureCount .. "|r")
	end

	local failed = {}
	for testName, data in pairs(self.tests) do
		if not data.result then
			failed[#failed + 1] = testName
				.. ": expected "
				.. tostring(data.expected)
				.. ", got "
				.. tostring(data.actual)
				.. (data.err and (" (" .. tostring(data.err) .. ")") or "")
		end
	end
	table.sort(failed)

	if self.record then
		self.record({
			suite = self.suiteName,
			successes = self.successCount,
			failures = self.failureCount,
			failed = failed,
		})
	end

	if self.failureCount > 0 then
		local lines = {}
		for _, line in ipairs(failed) do
			lines[#lines + 1] = "|cffff0000Failure: " .. line .. "|r"
		end
		self.raiseError(table.concat(lines, "|n\n") .. "|n\n")
	end
end

-- ── Results store ─────────────────────────────────────────────────────────────

---@class LibGameTestStore
local Store = {}
Store.__index = Store

--- Create a store that keeps suite results in a table that is saved with the addon.
---@param opts {root: fun(): table?, addonVersion?: string|fun(): string, printLine?: fun(text: string), maxNotes?: number}
--- `root` returns the table the suites live in (for example `MyDB.global.testResults`),
--- creating it when it does not exist yet, or nil while the saved variables are not ready.
---@return LibGameTestStore
function lib:NewResultsStore(opts)
	assert(type(opts) == "table" and type(opts.root) == "function", "NewResultsStore needs opts.root")
	local store = setmetatable({}, Store)
	store.rootFn = opts.root
	store.addonVersion = opts.addonVersion
	store.printLine = opts.printLine or print
	store.maxNotes = opts.maxNotes or 200
	return store
end

function Store:_entry(suite, reset)
	local root = self.rootFn()
	if not root then
		return nil
	end
	if reset or not root[suite] then
		local version = self.addonVersion
		if type(version) == "function" then
			version = version()
		end
		local build, interface
		if GetBuildInfo then
			local _, b, _, i = GetBuildInfo()
			build, interface = b, i
		end
		-- WoW provides `date`; plain Lua keeps it at os.date.
		local formatDate = date or (os and os.date)
		root[suite] = {
			time = formatDate and formatDate("%Y-%m-%d %H:%M:%S") or "",
			addonVersion = version,
			interface = interface,
			build = build,
			notes = {},
		}
	end
	return root[suite]
end

--- Start a fresh record for a suite; call at the top of a run.
---@param suite string
function Store:Begin(suite)
	self:_entry(suite, true)
end

--- Print a diagnostic line and keep it with the suite's results.
---@param suite string
---@param text string
function Store:Note(suite, text)
	self.printLine(text)
	local entry = self:_entry(suite)
	if entry and #entry.notes < self.maxNotes then
		entry.notes[#entry.notes + 1] = text
	end
end

--- A function that notes lines for one suite.
---@param suite string
---@return fun(text: string)
function Store:Emitter(suite)
	return function(text)
		self:Note(suite, text)
	end
end

--- Save a finished suite's counts and failed assertions. Pass this (as a closure) to a
--- runner's `record` option.
---@param result LibGameTestResult
function Store:Record(result)
	local entry = self:_entry(result.suite)
	if not entry then
		return
	end
	entry.successes = result.successes
	entry.failures = result.failures
	entry.failed = result.failed
end

--- Runner options that record into this store.
---@param extra? table other runner options (printHeader, printLine, raiseError)
---@return table
function Store:RunnerOptions(extra)
	local opts = {}
	for k, v in pairs(extra or {}) do
		opts[k] = v
	end
	opts.record = function(result)
		self:Record(result)
	end
	return opts
end

-- ── Waiting for items ─────────────────────────────────────────────────────────

--- Run `callback(loaded, total)` once every item has loaded, or after a timeout. An item
--- the client has never cached has no tooltip or info until it loads, so a check that
--- needs one waits here first.
---@param items (number|string)[] item IDs or item links
---@param callback fun(loaded: number, total: number)
---@param opts? {timeout?: number, settle?: number}
--- `timeout` (default 10) bounds the wait for items the server never sends.
--- `settle` (default 1) is a pause after the last item, since a tooltip can fill in a
--- moment after the item data.
function lib:WhenItemsLoaded(items, callback, opts)
	opts = opts or {}
	local timeout = opts.timeout or 10
	local settle = opts.settle or 1
	local total = #items
	local loaded, finished = 0, false

	local function finish()
		if finished then
			return
		end
		finished = true
		C_Timer.After(settle, function()
			callback(loaded, total)
		end)
	end

	if total == 0 or not (Item and Item.CreateFromItemID and Item.CreateFromItemLink) then
		finish()
		return
	end

	for _, item in ipairs(items) do
		local created = type(item) == "number" and Item:CreateFromItemID(item) or Item:CreateFromItemLink(item)
		created:ContinueOnItemLoad(function()
			loaded = loaded + 1
			if loaded == total then
				finish()
			end
		end)
	end
	C_Timer.After(timeout, finish)
end

-- ── Debug buttons ─────────────────────────────────────────────────────────────

---@class LibGameTestButtons
---@field Show fun(self: LibGameTestButtons)
---@field Hide fun(self: LibGameTestButtons)
---@field Toggle fun(self: LibGameTestButtons)
---@field IsShown fun(self: LibGameTestButtons): boolean
local Buttons = {}
Buttons.__index = Buttons

--- Create a stack of buttons in the middle of the screen, so a check that is too long to
--- type into chat can run from a click. A "Reload UI" button is always added last: the
--- game writes SavedVariables only on a reload or logout.
---@param specs {[1]: string, [2]: fun()}[] label and click handler per button, top to bottom
---@param opts? {autoShowAfterReload?: boolean, hideOnMove?: boolean, reload?: boolean, width?: number, height?: number, strata?: string, x?: number, y?: number, createFrame?: function}
--- `autoShowAfterReload` (default true) shows the buttons after a /reload, and
--- `hideOnMove` (default true) puts them away when the character moves. Showing them with
--- `Toggle` leaves them up until toggled off. Right-drag a button to move it.
---@return LibGameTestButtons
function lib:NewDebugButtons(specs, opts)
	opts = opts or {}
	local createFrame = opts.createFrame or CreateFrame
	local controller = setmetatable({}, Buttons)
	controller.specs = specs
	controller.opts = {
		autoShowAfterReload = opts.autoShowAfterReload ~= false,
		hideOnMove = opts.hideOnMove ~= false,
		reload = opts.reload ~= false,
		width = opts.width or 140,
		height = opts.height or 32,
		strata = opts.strata or "DIALOG",
		x = opts.x or 0,
		y = opts.y or 80,
	}
	controller.createFrame = createFrame
	controller.autoShown = false

	if controller.opts.autoShowAfterReload then
		controller:_listen()
	end
	return controller
end

function Buttons:_makeButton(label, anchorTo, onClick)
	local o = self.opts
	local button = self.createFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
	button:SetSize(o.width, o.height)
	button:SetText(label)
	button:SetFrameStrata(o.strata)
	button:SetMovable(true)
	button:EnableMouse(true)
	button:RegisterForDrag("RightButton")
	button:SetScript("OnDragStart", button.StartMoving)
	button:SetScript("OnDragStop", button.StopMovingOrSizing)
	button:SetScript("OnClick", onClick)
	if anchorTo then
		button:SetPoint("TOP", anchorTo, "BOTTOM", 0, -4)
	else
		button:SetPoint("CENTER", UIParent, "CENTER", o.x, o.y)
	end
	button:Hide()
	return button
end

function Buttons:_ensure()
	if self.buttons then
		return
	end
	self.buttons = {}
	local all = {}
	for _, spec in ipairs(self.specs) do
		all[#all + 1] = spec
	end
	if self.opts.reload then
		all[#all + 1] = {
			"Reload UI",
			function()
				ReloadUI()
			end,
		}
	end
	for _, spec in ipairs(all) do
		self.buttons[#self.buttons + 1] = self:_makeButton(spec[1], self.buttons[#self.buttons], spec[2])
	end
end

function Buttons:_set(shown)
	self:_ensure()
	for _, button in ipairs(self.buttons) do
		button:SetShown(shown)
	end
end

function Buttons:Show()
	self.autoShown = false
	self:_set(true)
end

function Buttons:Hide()
	self.autoShown = false
	self:_set(false)
end

function Buttons:IsShown()
	return self.buttons ~= nil and self.buttons[1]:IsShown()
end

function Buttons:Toggle()
	self:_ensure()
	self.autoShown = false
	self:_set(not self.buttons[1]:IsShown())
end

function Buttons:_hideIfAutoShown()
	if self.autoShown then
		self.autoShown = false
		self:_set(false)
	end
end

function Buttons:_listen()
	local frame = self.createFrame("Frame")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	-- A client without the movement event falls back to watching the character's speed.
	local hasMovementEvent = self.opts.hideOnMove and pcall(frame.RegisterEvent, frame, "PLAYER_STARTED_MOVING")
	frame:SetScript("OnEvent", function(_, event, _, isReloadingUi)
		if event == "PLAYER_ENTERING_WORLD" then
			if isReloadingUi then
				self:_set(true)
				self.autoShown = true
			end
		elseif event == "PLAYER_STARTED_MOVING" then
			self:_hideIfAutoShown()
		end
	end)
	if self.opts.hideOnMove and not hasMovementEvent then
		frame:SetScript("OnUpdate", function()
			if self.autoShown and GetUnitSpeed and GetUnitSpeed("player") > 0 then
				self:_hideIfAutoShown()
			end
		end)
	end
	self.eventFrame = frame
end

return lib
