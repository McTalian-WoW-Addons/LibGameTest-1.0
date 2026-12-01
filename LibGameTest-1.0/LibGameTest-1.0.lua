--- LibGameTest-1.0
--- An in-game test runner, a results store that survives a /reload and keeps a short history,
--- a results window, a wait-for-items helper and a stack of debug buttons, for WoW addons that
--- want to check themselves on every client.
---
--- The results store writes `testResults[suite]` in a fixed shape (see README) so a tool
--- outside the game can read the SavedVariables file after a reload and report a pass/fail
--- matrix per game flavor.
---
--- Works under LibStub and, for specs outside the game, as a plain `dofile`.

---@class LibGameTest
local lib

local MAJOR, MINOR = "LibGameTest-1.0", 2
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

-- WoW provides `date` and `time`; plain Lua keeps them in `os`.
local function formatDate(fmt)
	local fn = date or (os and os.date)
	return fn and fn(fmt) or ""
end

local function now()
	local fn = time or (os and os.time)
	return fn and fn() or nil
end

--- Create a store that keeps suite results in a table that is saved with the addon.
---@param opts {root: fun(): table?, addonVersion?: string|fun(): string, printLine?: fun(text: string), maxNotes?: number, maxHistory?: number, maxHistoryAge?: number, historyNotes?: number}
--- `root` returns the table the suites live in (for example `MyDB.global.testResults`),
--- creating it when it does not exist yet, or nil while the saved variables are not ready.
--- `maxHistory` (default 10, 0 turns history off) is how many earlier runs each suite keeps.
--- `maxHistoryAge` (seconds, default none) also drops earlier runs older than that.
--- `historyNotes` (default 20) is how many note lines an earlier run keeps.
---@return LibGameTestStore
function lib:NewResultsStore(opts)
	assert(type(opts) == "table" and type(opts.root) == "function", "NewResultsStore needs opts.root")
	local store = setmetatable({}, Store)
	store.rootFn = opts.root
	store.addonVersion = opts.addonVersion
	store.printLine = opts.printLine or print
	store.maxNotes = opts.maxNotes or 200
	store.maxHistory = opts.maxHistory or 10
	store.maxHistoryAge = opts.maxHistoryAge
	store.historyNotes = opts.historyNotes or 20
	store.listeners = {}
	return store
end

-- A copy of a finished run for the history list: no nested history, notes trimmed.
function Store:_archive(entry)
	local item = {}
	for k, v in pairs(entry) do
		if k ~= "history" and k ~= "notes" then
			item[k] = v
		end
	end
	local notes = {}
	for i = 1, math.min(#(entry.notes or {}), self.historyNotes) do
		notes[i] = entry.notes[i]
	end
	item.notes = notes
	return item
end

function Store:_prune(history)
	local cutoff = self.maxHistoryAge and now()
	cutoff = cutoff and (cutoff - self.maxHistoryAge)
	local kept = {}
	for _, item in ipairs(history) do
		if #kept >= self.maxHistory then
			break
		end
		if not (cutoff and item.timestamp and item.timestamp < cutoff) then
			kept[#kept + 1] = item
		end
	end
	return kept
end

local function hasResults(entry)
	return entry.successes ~= nil or (entry.notes and #entry.notes > 0)
end

function Store:_entry(suite, reset)
	local root = self.rootFn()
	if not root then
		return nil
	end
	local previous = root[suite]
	if reset or not previous then
		local version = self.addonVersion
		if type(version) == "function" then
			version = version()
		end
		local build, interface
		if GetBuildInfo then
			local _, b, _, i = GetBuildInfo()
			build, interface = b, i
		end
		local history = {}
		if previous then
			if self.maxHistory > 0 and hasResults(previous) then
				history[1] = self:_archive(previous)
			end
			for _, item in ipairs(previous.history or {}) do
				history[#history + 1] = item
			end
		end
		history = self:_prune(history)
		root[suite] = {
			time = formatDate("%Y-%m-%d %H:%M:%S"),
			timestamp = now(),
			addonVersion = version,
			interface = interface,
			build = build,
			notes = {},
			history = #history > 0 and history or nil,
		}
	end
	return root[suite]
end

function Store:_changed(suite)
	for _, fn in ipairs(self.listeners) do
		fn(suite)
	end
end

--- Call `fn(suite)` after any change to the store, for example to redraw a window.
---@param fn fun(suite: string)
function Store:OnChange(fn)
	self.listeners[#self.listeners + 1] = fn
end

--- Start a fresh record for a suite; call at the top of a run. The previous run moves to
--- the suite's history.
---@param suite string
function Store:Begin(suite)
	if self:_entry(suite, true) then
		self:_changed(suite)
	end
end

--- Print a diagnostic line and keep it with the suite's results.
---@param suite string
---@param text string
function Store:Note(suite, text)
	self.printLine(text)
	local entry = self:_entry(suite)
	if entry and #entry.notes < self.maxNotes then
		entry.notes[#entry.notes + 1] = text
		self:_changed(suite)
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
	self:_changed(result.suite)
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

--- The names of the suites in the store, sorted.
---@return string[]
function Store:Suites()
	local root = self.rootFn()
	local names = {}
	for name, entry in pairs(root or {}) do
		if type(name) == "string" and type(entry) == "table" then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	return names
end

--- The latest run of a suite, in the saved shape, or nil.
---@param suite string
---@return table?
function Store:Get(suite)
	local root = self.rootFn()
	return root and root[suite] or nil
end

-- Strip color codes and turn links into their bracketed text.
local function plain(text)
	text = tostring(text)
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:gsub("|H.-|h(.-)|h", "%1")
	text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
	text = text:gsub("|n", "\n")
	return text
end

local function runSummary(entry)
	local counts
	if entry.successes then
		counts = entry.successes .. " passed, " .. (entry.failures or 0) .. " failed"
	else
		counts = #(entry.notes or {}) .. " notes"
	end
	local meta = {}
	for _, key in ipairs({ "addonVersion", "interface", "build" }) do
		if entry[key] ~= nil then
			meta[#meta + 1] = tostring(entry[key])
		end
	end
	return (entry.time or "?") .. "  " .. counts .. (#meta > 0 and ("  (" .. table.concat(meta, " / ") .. ")") or "")
end

--- The results as text, for a window or for pasting into a bug report.
---@param opts? {suites?: string[], notes?: boolean, history?: boolean, plain?: boolean}
--- `suites` defaults to every suite. `notes` (default true) and `history` (default true)
--- choose the detail. `plain` strips color codes and links.
---@return string
function Store:Format(opts)
	opts = opts or {}
	local clean = opts.plain and plain or tostring
	local lines = {}
	local function add(text)
		lines[#lines + 1] = clean(text)
	end
	local suites = opts.suites or self:Suites()
	for i, suite in ipairs(suites) do
		local entry = self:Get(suite)
		if entry then
			if i > 1 then
				lines[#lines + 1] = ""
			end
			local mark = (entry.failures or 0) > 0 and "FAIL" or (entry.successes and "PASS" or "NOTES")
			add("== " .. suite .. " [" .. mark .. "] ==")
			add(runSummary(entry))
			for _, line in ipairs(entry.failed or {}) do
				add("  x " .. line)
			end
			if opts.notes ~= false then
				for _, line in ipairs(entry.notes or {}) do
					add("  " .. line)
				end
			end
			if opts.history ~= false and entry.history and #entry.history > 0 then
				add("  History:")
				for _, item in ipairs(entry.history) do
					add("    " .. runSummary(item))
					for _, line in ipairs(item.failed or {}) do
						add("      x " .. line)
					end
				end
			end
		end
	end
	if #lines == 0 then
		return "No results yet."
	end
	return table.concat(lines, "\n")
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

-- ── Results window ────────────────────────────────────────────────────────────

---@class LibGameTestWindow
local Window = {}
Window.__index = Window

--- Create a window that shows a results store as text, so a run can be read without chat
--- or a reload. The text sits in an edit box: click **Select all** and copy it into a bug
--- report. The window redraws while a run records into the store.
---@param store LibGameTestStore
---@param opts? {title?: string, run?: {[1]: string, [2]: fun()}[], width?: number, height?: number, strata?: string, notes?: boolean, history?: boolean, createFrame?: function}
--- `run` adds a button per suite (label and click handler) along the bottom.
--- `notes` and `history` (default true) set the starting detail; buttons toggle them.
---@return LibGameTestWindow
function lib:NewResultsWindow(store, opts)
	assert(type(store) == "table" and store.Format, "NewResultsWindow needs a results store")
	opts = opts or {}
	local window = setmetatable({}, Window)
	window.store = store
	window.createFrame = opts.createFrame or CreateFrame
	window.opts = {
		title = opts.title or "Test results",
		run = opts.run or {},
		width = opts.width or 560,
		height = opts.height or 420,
		strata = opts.strata or "DIALOG",
	}
	window.showNotes = opts.notes ~= false
	window.showHistory = opts.history ~= false
	store:OnChange(function()
		window:_scheduleRefresh()
	end)
	return window
end

local BUTTON_HEIGHT, PAD = 22, 8

function Window:_button(parent, label, width, onClick)
	local button = self.createFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, BUTTON_HEIGHT)
	button:SetText(label)
	button:SetScript("OnClick", onClick)
	return button
end

-- Lay buttons left to right from an anchor point at the bottom of the frame.
local function row(buttons, frame, y)
	for i, button in ipairs(buttons) do
		if i == 1 then
			button:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD + 4, y)
		else
			button:SetPoint("LEFT", buttons[i - 1], "RIGHT", 4, 0)
		end
	end
end

function Window:_ensure()
	if self.frame then
		return
	end
	local o = self.opts
	local frame = self.createFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
	frame:SetSize(o.width, o.height)
	frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	frame:SetFrameStrata(o.strata)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	if frame.TitleText then
		frame.TitleText:SetText(o.title)
	end
	frame:Hide()
	self.frame = frame

	-- Controls: detail toggles and copy on one row, run buttons on the row below it.
	self.notesButton = self:_button(frame, "", 100, function()
		self.showNotes = not self.showNotes
		self:Refresh()
	end)
	self.historyButton = self:_button(frame, "", 100, function()
		self.showHistory = not self.showHistory
		self:Refresh()
	end)
	local selectAll = self:_button(frame, "Select all", 90, function()
		self.editBox:SetFocus()
		self.editBox:HighlightText()
	end)
	local refresh = self:_button(frame, "Refresh", 80, function()
		self:Refresh()
	end)
	local runButtons = {}
	for _, spec in ipairs(o.run) do
		runButtons[#runButtons + 1] = self:_button(frame, spec[1], 90, spec[2])
	end
	local bottom = PAD
	if #runButtons > 0 then
		row(runButtons, frame, bottom)
		bottom = bottom + BUTTON_HEIGHT + 4
	end
	row({ self.notesButton, self.historyButton, selectAll, refresh }, frame, bottom)
	bottom = bottom + BUTTON_HEIGHT + PAD
	self.runButtons = runButtons

	local scroll = self.createFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 4, -30)
	scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -30, bottom)

	local editBox = self.createFrame("EditBox", nil, scroll)
	editBox:SetMultiLine(true)
	editBox:SetAutoFocus(false)
	editBox:SetFontObject(ChatFontNormal)
	editBox:SetWidth(o.width - 50)
	-- Read-only: typing puts the text back.
	editBox:SetScript("OnTextChanged", function(box, userInput)
		if userInput then
			box:SetText(self.text or "")
		end
	end)
	editBox:SetScript("OnEscapePressed", function(box)
		box:ClearFocus()
	end)
	scroll:SetScrollChild(editBox)
	self.scroll, self.editBox = scroll, editBox
end

--- Redraw the text from the store.
function Window:Refresh()
	self:_ensure()
	self.pending = false
	self.notesButton:SetText(self.showNotes and "Hide notes" or "Show notes")
	self.historyButton:SetText(self.showHistory and "Hide history" or "Show history")
	self.text = self.store:Format({ notes = self.showNotes, history = self.showHistory, plain = true })
	self.editBox:SetText(self.text)
end

-- Many notes can land in one frame during a run; redraw once after them.
function Window:_scheduleRefresh()
	if not self:IsShown() or self.pending then
		return
	end
	if C_Timer and C_Timer.After then
		self.pending = true
		C_Timer.After(0, function()
			if self:IsShown() then
				self:Refresh()
			end
			self.pending = false
		end)
	else
		self:Refresh()
	end
end

function Window:Show()
	self:Refresh()
	self.frame:Show()
end

function Window:Hide()
	if self.frame then
		self.frame:Hide()
	end
end

function Window:IsShown()
	return self.frame ~= nil and self.frame:IsShown()
end

function Window:Toggle()
	if self:IsShown() then
		self:Hide()
	else
		self:Show()
	end
end

return lib
