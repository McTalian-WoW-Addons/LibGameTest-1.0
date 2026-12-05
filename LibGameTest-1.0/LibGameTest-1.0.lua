--- LibGameTest-1.0
--- An in-game test runner, a results store that survives a /reload and keeps a short history,
--- a tagged step runner that ends with a reload button, a results window, a wait-for-items
--- helper and a stack of debug buttons, for WoW addons that want to check themselves on every
--- client.
---
--- The results store writes `testResults[suite]` in a fixed shape (see README) so a tool
--- outside the game can read the SavedVariables file after a reload and report a pass/fail
--- matrix per game flavor.
---
--- Works under LibStub and, for specs outside the game, as a plain `dofile`.

---@class LibGameTest
local lib

local MAJOR, MINOR = "LibGameTest-1.0", 4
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
---@field skipCount number
---@field currentSection string?
local Runner = {}
Runner.__index = Runner

local function describeFailure(data)
	return "expected "
		.. tostring(data.expected)
		.. ", got "
		.. tostring(data.actual)
		.. (data.err and (" (" .. tostring(data.err) .. ")") or "")
end

---@class LibGameTestCase
---@field suite string
---@field section string?
---@field name string
---@field ok boolean? nil for a skipped case
---@field detail string? "expected X, got Y (error)" when the assertion failed
---@field skip string? why the case was skipped; a skipped case is neither a pass nor a failure

---@class LibGameTestResult
---@field suite string
---@field successes number
---@field failures number
---@field failed string[] One "name: expected X, got Y" entry per failed assertion

--- Create a runner for one suite.
---@param suiteName string e.g. "Smoke Test"
---@param opts? {printHeader: fun(msg: string), printLine: fun(msg: string), raiseError: fun(msg: string), record: fun(result: LibGameTestResult), onCase: fun(case: LibGameTestCase)}
--- `onCase` runs after every assertion, so a store or window can show a run as it goes.
---@return LibGameTestRunner
function lib:NewRunner(suiteName, opts)
	opts = opts or {}
	local runner = setmetatable({}, Runner)
	runner.suiteName = suiteName
	runner.printHeader = opts.printHeader or print
	runner.printLine = opts.printLine or print
	runner.raiseError = opts.raiseError or error
	runner.record = opts.record
	runner.onCase = opts.onCase
	runner:reset()
	return runner
end

function Runner:reset()
	self.tests = {}
	self.dotSummary = ""
	self.successCount = 0
	self.failureCount = 0
	self.skipCount = 0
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
	if self.onCase then
		self.onCase({
			suite = self.suiteName,
			section = self.currentSection,
			name = testName,
			ok = passed,
			detail = not passed and describeFailure(self.tests[testName]) or nil,
		})
	end
end

--- Record a case that could not be checked here. It counts as neither pass nor failure.
---@param testName string
---@param reason? string
function Runner:skip(testName, reason)
	self.dotSummary = self.dotSummary .. "|cff9d9d9d-|r"
	self.skipCount = self.skipCount + 1
	if self.onCase then
		self.onCase({
			suite = self.suiteName,
			section = self.currentSection,
			name = testName,
			skip = reason or "skipped",
		})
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
	if self.skipCount > 0 then
		self.printLine("|cff9d9d9dSkipped: " .. self.skipCount .. "|r")
	end

	local failed = {}
	for testName, data in pairs(self.tests) do
		if not data.result then
			failed[#failed + 1] = testName .. ": " .. describeFailure(data)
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
---@param opts {root: fun(): table?, addonVersion?: string|fun(): string, printLine?: fun(text: string), maxNotes?: number, maxCases?: number, maxHistory?: number, maxHistoryAge?: number, historyNotes?: number}
--- `root` returns the table the suites live in (for example `MyDB.global.testResults`),
--- creating it when it does not exist yet, or nil while the saved variables are not ready.
--- `maxHistory` (default 10, 0 turns history off) is how many earlier runs each suite keeps.
--- `maxHistoryAge` (seconds, default none) also drops earlier runs older than that.
--- `historyNotes` (default 20) is how many note lines an earlier run keeps.
--- `maxCases` (default 500) is how many assertions the latest run lists one by one.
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
	store.maxCases = opts.maxCases or 500
	store.listeners = {}
	store.live = {}
	store.caseIndex = {}
	return store
end

-- How many cases a run skipped. An earlier run has no case list, only `skipCount`.
local function skippedCount(entry)
	if not entry.cases then
		return entry.skipCount or 0
	end
	local n = 0
	for _, c in ipairs(entry.cases) do
		if c.skip then
			n = n + 1
		end
	end
	return n
end

-- A finished run that skipped cases and neither passed nor failed any.
local function onlySkipped(entry)
	return entry.successes == 0 and (entry.failures or 0) == 0 and skippedCount(entry) > 0
end

-- A copy of a finished run for the history list: no nested history or case list, notes
-- trimmed. `caseCount` stays so the next run can show its progress, and `skipCount` so an
-- earlier run that only skipped does not read as a pass.
function Store:_archive(entry)
	local skips = skippedCount(entry)
	local item = {
		caseCount = entry.cases and #entry.cases or entry.caseCount,
		skipCount = skips > 0 and skips or nil,
	}
	for k, v in pairs(entry) do
		if k ~= "history" and k ~= "notes" and k ~= "cases" then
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
	return entry.successes ~= nil
		or entry.running
		or (entry.notes and #entry.notes > 0)
		or (entry.cases and #entry.cases > 0)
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
			cases = {},
			history = #history > 0 and history or nil,
		}
	end
	return root[suite]
end

function Store:_changed(suite, kind)
	for _, fn in ipairs(self.listeners) do
		fn(suite, kind)
	end
end

--- Call `fn(suite, kind)` after any change to the store, for example to redraw a window.
--- `kind` is "begin", "note", "case" or "record".
---@param fn fun(suite: string, kind: string)
function Store:OnChange(fn)
	self.listeners[#self.listeners + 1] = fn
end

--- Start a fresh record for a suite; call at the top of a run. The previous run moves to
--- the suite's history. The suite counts as running until `Record` or `Finish`.
---@param suite string
---@param opts? {notesOnly?: boolean}
--- `notesOnly` starts a suite that only records notes and ends with no call: it never
--- counts as running.
function Store:Begin(suite, opts)
	local entry = self:_entry(suite, true)
	if entry then
		if not (opts and opts.notesOnly) then
			-- Cleared by Record or Finish. Still set after a reload means the run stopped
			-- part way.
			entry.running = true
			self.live[suite] = true
		end
		self:_changed(suite, "begin")
	end
end

--- End a suite's run without counts, for a suite that only records notes and finishes
--- later than `Begin` (for example after a timer). A runner's suite ends with `Record`.
---@param suite string
function Store:Finish(suite)
	local root = self.rootFn()
	local entry = root and root[suite]
	self.live[suite] = nil
	if entry then
		entry.running = nil
		self:_changed(suite, "record")
	end
end

--- Whether a suite's run started in this session and has not recorded yet.
---@param suite string
---@return boolean
function Store:IsRunning(suite)
	return self.live[suite] == true
end

--- Keep one assertion with the suite's latest run. Wired up by RunnerOptions; a later
--- assertion with the same name replaces the earlier one. A case with `skip` (the reason) is
--- stored without `ok`, so it counts as neither pass nor failure.
---@param suite string
---@param case LibGameTestCase
function Store:Case(suite, case)
	local entry = self:_entry(suite)
	if not entry then
		return
	end
	entry.cases = entry.cases or {}
	local index = self.caseIndex[suite]
	if not index or index.cases ~= entry.cases then
		index = { cases = entry.cases, byName = {} }
		for i, c in ipairs(entry.cases) do
			index.byName[c.name] = i
		end
		self.caseIndex[suite] = index
	end
	local i = index.byName[case.name]
	if not i then
		if #entry.cases >= self.maxCases then
			return
		end
		i = #entry.cases + 1
		index.byName[case.name] = i
	end
	local ok = case.ok
	if case.skip then
		ok = nil
	end
	entry.cases[i] = { section = case.section, name = case.name, ok = ok, detail = case.detail, skip = case.skip }
	self:_changed(suite, "case")
end

--- How many assertions the suite's previous run had, or nil; the window uses it as the
--- expected total while a run is going.
---@param suite string
---@return number?
function Store:Expected(suite)
	local entry = self:Get(suite)
	local last = entry and entry.history and entry.history[1]
	return last and last.caseCount or nil
end

--- Print a diagnostic line and keep it with the suite's results.
---@param suite string
---@param text string
function Store:Note(suite, text)
	self.printLine(text)
	local entry = self:_entry(suite)
	if entry and #entry.notes < self.maxNotes then
		entry.notes[#entry.notes + 1] = text
		self:_changed(suite, "note")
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
	entry.running = nil
	self.live[result.suite] = nil
	self:_changed(result.suite, "record")
end

--- Runner options that record into this store.
--- A `record` or `onCase` in `extra` still runs, after the store's.
---@param extra? table other runner options (printHeader, printLine, raiseError, record, onCase)
---@return table
function Store:RunnerOptions(extra)
	local opts = {}
	for k, v in pairs(extra or {}) do
		opts[k] = v
	end
	local record, onCase = opts.record, opts.onCase
	opts.record = function(result)
		self:Record(result)
		if record then
			record(result)
		end
	end
	opts.onCase = function(case)
		self:Case(case.suite, case)
		if onCase then
			onCase(case)
		end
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
		local skips = skippedCount(entry)
		if skips > 0 then
			counts = counts .. ", " .. skips .. " skipped"
		end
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
			if entry.running then
				mark = self:IsRunning(suite) and "RUNNING" or "DID NOT FINISH"
			elseif onlySkipped(entry) then
				mark = "SKIPPED"
			end
			add("== " .. suite .. " [" .. mark .. "] ==")
			add(runSummary(entry))
			for _, line in ipairs(entry.failed or {}) do
				add("  x " .. line)
			end
			for _, c in ipairs(entry.cases or {}) do
				if c.skip then
					add("  - " .. c.name .. ": skipped, " .. c.skip)
				end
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

-- ── Verify: tagged steps ──────────────────────────────────────────────────────

---@class LibGameTestStep
---@field name string
---@field tags? string[]
---@field timeout? number Seconds an async step has to call `ctx:done()` (default 25)
---@field async? boolean The step ends at `ctx:done()` instead of when `run` returns
---@field run fun(ctx: LibGameTestContext)

---@class LibGameTestSelection
---@field words string[] What was asked for, lowercased
---@field tags string[] The tags that picked the steps; empty for `all`
---@field ran string[] Steps that were started
---@field notRun string[] Steps the words did not pick
---@field skipped {name: string, reason: string}[] Cases skipped with `ctx:skip`
---@field errored {name: string, error: string}[] Steps that raised an error
---@field timedOut string[] Async steps that never called `ctx:done()`

---@class LibGameTestContext
---@field undo {set: fun(self: any, target: table, key: any, value: any)}
local Context = {}
Context.__index = Context

-- A context is closed once its step ends. A late callback of a timed-out step must not add
-- cases to a later step, or change a setting that nothing would put back.
local function newContext(verify)
	local ctx = setmetatable({ verify = verify, closed = false, finished = false, restores = {} }, Context)
	ctx.undo = {
		--- Set target[key] for the length of the step. A key the table did not hold itself
		--- goes back to nil, so a metatable default shows through again.
		set = function(_, target, key, value)
			if ctx.closed then
				return
			end
			local previous = rawget(target, key)
			target[key] = value
			ctx.restores[#ctx.restores + 1] = function()
				target[key] = previous
			end
		end,
	}
	return ctx
end

--- Record that `actual` equals `expected`.
---@param actual any
---@param expected any
---@param name string `Area: what`
function Context:check(actual, expected, name)
	if not self.closed then
		self.verify.runner:assertEqual(actual, expected, name)
	end
end

--- Record that `value` is neither nil nor false.
---@param value any
---@param name string `Area: what`
function Context:isTrue(value, name)
	self:check(value and true or false, true, name)
end

--- Record a case this client cannot check. It is not a failure.
---@param name string `Area: what`
---@param reason string
function Context:skip(name, reason)
	if self.closed then
		return
	end
	reason = reason or "skipped"
	local skipped = self.verify.selection.skipped
	skipped[#skipped + 1] = { name = name, reason = reason }
	self.verify.runner:skip(name, reason)
end

--- Print a diagnostic line and keep it with the results.
---@param text string
function Context:note(text)
	if not self.closed then
		self.verify.store:Note(self.verify.suite, text)
	end
end

--- End an async step.
function Context:done()
	if self.closed or self.finished then
		return
	end
	self.finished = true
	-- Still inside `run`: the step is closed when it returns.
	if self.onDone then
		self.onDone()
	end
end

function Context:_close()
	self.closed = true
	for i = #self.restores, 1, -1 do
		local ok, err = pcall(self.restores[i])
		if not ok then
			self.verify.store:Note(self.verify.suite, "Verify could not undo a change: " .. tostring(err))
		end
	end
	self.restores = {}
end

---@class LibGameTestVerify
---@field store LibGameTestStore
---@field suite string
---@field steps LibGameTestStep[]
---@field running boolean
---@field noReload boolean Whether the latest run was asked for with `noreload`
---@field selection LibGameTestSelection? The latest run's record
local Verify = {}
Verify.__index = Verify

--- Create a step runner that saves its results in `store`.
---@param store LibGameTestStore
---@param opts? {suite?: string, printLine?: fun(msg: string), printHeader?: fun(msg: string), defaultTags?: string[], createFrame?: function}
--- `suite` (default "Verify") names the saved suite. `defaultTags` (default `core` and
--- `recent`) pick the steps when no tag is asked for.
---@return LibGameTestVerify
function lib:NewVerify(store, opts)
	assert(type(store) == "table" and store.Begin, "NewVerify needs a results store")
	opts = opts or {}
	local verify = setmetatable({}, Verify)
	verify.store = store
	verify.suite = opts.suite or "Verify"
	verify.printLine = opts.printLine or print
	verify.defaultTags = opts.defaultTags or { "core", "recent" }
	verify.steps = {}
	verify.running = false
	verify.noReload = false
	verify.createFrame = opts.createFrame
	verify.runner = lib:NewRunner(
		verify.suite,
		store:RunnerOptions({
			printLine = verify.printLine,
			printHeader = opts.printHeader or print,
			-- A failed check must not stop the caller; the failures are in the saved results.
			raiseError = function() end,
		})
	)
	return verify
end

--- Register a step. Steps run in the order they were registered.
---@param step LibGameTestStep
function Verify:Step(step)
	assert(type(step) == "table" and type(step.name) == "string", "Step needs a name")
	assert(type(step.run) == "function", "Step needs a run function")
	self.steps[#self.steps + 1] = step
end

function Verify:_knownTags()
	local seen, tags = {}, {}
	for _, step in ipairs(self.steps) do
		for _, tag in ipairs(step.tags or {}) do
			tag = tag:lower()
			if not seen[tag] then
				seen[tag] = true
				tags[#tags + 1] = tag
			end
		end
	end
	table.sort(tags)
	return tags, seen
end

local function parseWords(input)
	if type(input) == "table" then
		input = table.concat(input, " ")
	end
	local parsed = { words = {}, tags = {} }
	local seen = {}
	for word in (input or ""):lower():gmatch("%S+") do
		parsed.words[#parsed.words + 1] = word
		if word == "list" or word == "all" or word == "noreload" then
			parsed[word] = true
		elseif not seen[word] then
			seen[word] = true
			parsed.tags[#parsed.tags + 1] = word
		end
	end
	return parsed
end

local function pickedBy(step, wanted)
	for _, tag in ipairs(step.tags or {}) do
		if wanted[tag:lower()] then
			return true
		end
	end
	return false
end

--- Run the steps the words pick, one after another. `list` prints every step with its tags
--- and runs nothing; `all` picks every step; `noreload` asks for no reload prompt; any other
--- word is a tag; no tags picks the steps with a default tag. A run that ends without
--- `noreload` shows a frame with a Reload button.
---@param words? string|string[] e.g. the slash command's message
---@return boolean started false for `list`, an unknown tag, or while a run is going
function Verify:Run(words)
	local parsed = parseWords(words)
	local known, isKnown = self:_knownTags()

	if parsed.list then
		for _, step in ipairs(self.steps) do
			self.printLine(step.name .. " [" .. table.concat(step.tags or {}, ", ") .. "]")
		end
		return false
	end

	local unknown = {}
	for _, tag in ipairs(parsed.tags) do
		if not isKnown[tag] then
			unknown[#unknown + 1] = tag
		end
	end
	if #unknown > 0 then
		self.printLine("Unknown tag: " .. table.concat(unknown, ", ") .. ". Known tags: " .. table.concat(known, ", "))
		return false
	end

	if self.running then
		self.printLine(self.suite .. " is already running.")
		return false
	end

	local tags = {}
	if not parsed.all then
		for _, tag in ipairs(#parsed.tags > 0 and parsed.tags or self.defaultTags) do
			tags[#tags + 1] = tag:lower()
		end
	end
	local wanted = {}
	for _, tag in ipairs(tags) do
		wanted[tag] = true
	end

	local selection =
		{ words = parsed.words, tags = tags, ran = {}, notRun = {}, skipped = {}, errored = {}, timedOut = {} }
	local selected = {}
	for _, step in ipairs(self.steps) do
		if parsed.all or pickedBy(step, wanted) then
			selected[#selected + 1] = step
		else
			selection.notRun[#selection.notRun + 1] = step.name
		end
	end

	-- The last run's prompt would call this one finished.
	local prompt = lib.reloadPrompt
	if prompt and prompt.owner == self then
		prompt:Hide()
	end

	self.running = true
	self.noReload = parsed.noreload == true
	self.selection = selection
	self.runner:reset()
	self.store:Begin(self.suite)
	-- Saved from the start and filled in as the run goes, so a run that stops part way
	-- still says which step it reached.
	local entry = self.store:Get(self.suite)
	if entry then
		entry.selection = selection
	end

	self:_advance(selected, 1, #self.steps)
	return true
end

-- Run steps from `index` until one is left waiting for `ctx:done()`, or none are left.
function Verify:_advance(selected, index, total)
	for i = index, #selected do
		local waiting = self:_runStep(selected[i], function()
			-- On the next frame, so the rest of the finished step's callback runs first.
			C_Timer.After(0, function()
				self:_advance(selected, i + 1, total)
			end)
		end)
		if waiting then
			return
		end
	end
	self.store:Note(self.suite, "Verify ran " .. #self.selection.ran .. " of " .. total .. " steps")
	-- A run that checked nothing because nothing was picked must not read as a pass.
	if #selected == 0 then
		self.runner:assertEqual(false, true, "Verify: at least one step is picked")
	end
	self.runner:displayResults()
	self.store:Finish(self.suite)
	self.running = false
	self:_promptReload(total)
end

-- The library's one reload prompt. A frame of its own rather than a StaticPopup, which
-- taints on gamepad; the reload has to come from a click because ReloadUI is protected.
local function reloadPrompt(createFrame)
	if lib.reloadPrompt then
		return lib.reloadPrompt
	end
	-- Clients without the template have SetBackdrop on every frame.
	local frame = createFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	frame:SetSize(360, 100)
	frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	-- Above the results window, whose Run button can start the run.
	frame:SetFrameStrata("FULLSCREEN_DIALOG")
	-- A click on the background must not reach what is behind.
	frame:EnableMouse(true)
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true,
			tileSize = 32,
			edgeSize = 32,
			insets = { left = 11, right = 12, top = 12, bottom = 11 },
		})
	end

	local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	text:SetPoint("TOP", frame, "TOP", 0, -24)
	text:SetWidth(300)
	frame.text = text

	local reload = createFrame("Button", nil, frame, "UIPanelButtonTemplate")
	reload:SetSize(120, 24)
	reload:SetPoint("BOTTOM", frame, "BOTTOM", 0, 18)
	reload:SetText("Reload")
	reload:SetScript("OnClick", function()
		ReloadUI()
	end)

	local close = createFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
	close:SetScript("OnClick", function()
		frame:Hide()
	end)

	lib.reloadPrompt = frame
	return frame
end

-- Saved variables reach disk only on a reload or logout, so a finished run asks for one.
function Verify:_promptReload(total)
	local createFrame = self.createFrame or CreateFrame
	if self.noReload or not createFrame then
		self.printLine("Results save on the next /reload.")
		return
	end
	local frame = reloadPrompt(createFrame)
	frame.owner = self
	local message = "Verify finished: %d of %d steps. Click Reload to save results."
	frame.text:SetText(message:format(#self.selection.ran, total))
	frame:Show()
end

function Verify:_stepFailed(name, what, err)
	self.runner:assertEqual(false, true, name .. ": " .. what, err)
end

-- Returns true when the step is async and still going; `resume` is then called once it ends.
function Verify:_runStep(step, resume)
	local selection = self.selection
	selection.ran[#selection.ran + 1] = step.name
	self.runner:section(step.name)
	local ctx = newContext(self)

	local ok, err = pcall(step.run, ctx)
	if not ok then
		err = tostring(err)
		selection.errored[#selection.errored + 1] = { name = step.name, error = err }
		self:_stepFailed(step.name, "runs without an error", err)
	end
	if not ok or not step.async or ctx.finished then
		ctx:_close()
		return false
	end

	ctx.onDone = function()
		ctx:_close()
		resume()
	end
	local timeout = step.timeout or 25
	C_Timer.After(timeout, function()
		if ctx.closed then
			return
		end
		selection.timedOut[#selection.timedOut + 1] = step.name
		self:_stepFailed(step.name, "finishes in time", "no ctx:done() within " .. timeout .. " seconds")
		ctx:_close()
		resume()
	end)
	return true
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

local ICON = {
	pass = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t",
	fail = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14|t",
	running = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14:14|t",
}
local GREEN, RED, GREY, YELLOW = "|cff33ff33", "|cffff4040", "|cff9d9d9d", "|cffffd100"
local STATUS_TEXT = {
	pass = GREEN .. "Passed|r",
	fail = RED .. "Failed|r",
	running = YELLOW .. "Running|r",
	unfinished = RED .. "Did not finish|r",
	notes = GREY .. "Notes only|r",
	skipped = GREY .. "Skipped|r",
	none = GREY .. "Not run|r",
}
local STATUS_ICON = {
	pass = ICON.pass,
	fail = ICON.fail,
	running = ICON.running,
	unfinished = ICON.fail,
	notes = GREY .. "-|r",
	skipped = GREY .. "-|r",
	none = GREY .. "-|r",
}

local LIST_WIDTH, ROW_HEIGHT, BUTTON_HEIGHT, PAD = 200, 16, 22, 8

local function suiteStatus(store, suite, entry)
	if store:IsRunning(suite) then
		return "running"
	elseif not entry then
		return "none"
	elseif entry.running then
		return "unfinished"
	elseif (entry.failures or 0) > 0 then
		return "fail"
	elseif onlySkipped(entry) then
		return "skipped"
	elseif entry.successes then
		return "pass"
	end
	return "notes"
end

-- Pass and fail counts: from the cases while a run is going, else the recorded counts.
local function counts(entry)
	if not entry then
		return nil
	end
	if entry.successes and not entry.running then
		return entry.successes, entry.failures or 0
	end
	if entry.cases and #entry.cases > 0 then
		local ok, bad = 0, 0
		for _, c in ipairs(entry.cases) do
			if c.ok then
				ok = ok + 1
			elseif not c.skip then
				bad = bad + 1
			end
		end
		return ok, bad
	end
	return entry.successes, entry.failures
end

local function countText(ok, bad, skips)
	if not ok then
		return ""
	end
	return GREEN
		.. ok
		.. "|r"
		.. (bad and bad > 0 and (" / " .. RED .. bad .. "|r") or "")
		.. (skips and skips > 0 and ("  " .. GREY .. skips .. " skipped|r") or "")
end

local function entryCountText(entry)
	local ok, bad = counts(entry)
	return countText(ok, bad, entry and skippedCount(entry))
end

--- Create a window that shows a results store: a list of suites with pass/fail markers, and
--- the selected suite's assertions grouped by section, with failure details, notes and
--- earlier runs. It redraws as a run records, follows the suite that started last, and
--- shows progress against the previous run's assertion count. **Copy text** swaps in the
--- results as plain text for a bug report.
---@param store LibGameTestStore
---@param opts? {title?: string, run?: table<string, fun()|string>, width?: number, height?: number, strata?: string, followRuns?: boolean, createFrame?: function}
--- `run` maps a suite name to a function that runs it, or to the name of another suite
--- whose run also produces it (`["Smoke Test: Items"] = "Smoke Test"`); the **Run**
--- button calls the selected suite's. Suites in `run` are listed before they have results.
--- `followRuns` (default true) selects a suite when its run begins.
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
		width = opts.width or 760,
		height = opts.height or 480,
		strata = opts.strata or "DIALOG",
	}
	window.followRuns = opts.followRuns ~= false
	window.expanded = {}
	window.copyMode = false
	store:OnChange(function(suite, kind)
		if kind == "begin" and window.followRuns then
			window.selected = suite
		end
		window:_scheduleRefresh()
	end)
	return window
end

function Window:_button(parent, label, width, onClick)
	local button = self.createFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, BUTTON_HEIGHT)
	button:SetText(label)
	button:SetScript("OnClick", onClick)
	return button
end

function Window:_scroll(parent)
	local scroll = self.createFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
	local content = self.createFrame("Frame", nil, scroll)
	content:SetSize(1, 1)
	scroll:SetScrollChild(content)
	return scroll, content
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

	local bottom = PAD + BUTTON_HEIGHT + PAD

	-- Left: suites.
	self.listScroll, self.listContent = self:_scroll(frame)
	self.listScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 4, -30)
	self.listScroll:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD + 4, bottom)
	self.listScroll:SetWidth(LIST_WIDTH)
	self.listContent:SetWidth(LIST_WIDTH)
	self.listRows = {}

	-- Right: the selected suite's header, progress bar and details.
	local left = PAD + 4 + LIST_WIDTH + 30
	self.detailWidth = o.width - left - 34
	local header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	header:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -32)
	header:SetWidth(self.detailWidth)
	header:SetJustifyH("LEFT")
	self.header = header
	local sub = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
	sub:SetWidth(self.detailWidth)
	sub:SetJustifyH("LEFT")
	self.subHeader = sub

	local bar = self.createFrame("StatusBar", nil, frame)
	bar:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -6)
	bar:SetSize(self.detailWidth, 12)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(0.2, 0.8, 0.2)
	local barText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	barText:SetPoint("CENTER", bar, "CENTER", 0, 0)
	bar.text = barText
	bar:Hide()
	self.bar = bar

	self.detailScroll, self.detailContent = self:_scroll(frame)
	self.detailScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -78)
	self.detailScroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -30, bottom)
	self.detailContent:SetWidth(self.detailWidth)
	self.detailRows = {}

	-- Copy mode: the same area holds a read-only edit box with the results as text.
	local copyScroll = self.createFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
	copyScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -32)
	copyScroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -30, bottom)
	local editBox = self.createFrame("EditBox", nil, copyScroll)
	editBox:SetMultiLine(true)
	editBox:SetAutoFocus(false)
	editBox:SetFontObject(ChatFontNormal)
	editBox:SetWidth(self.detailWidth)
	editBox:SetScript("OnTextChanged", function(box, userInput)
		if userInput then
			box:SetText(self.copyText or "")
		end
	end)
	editBox:SetScript("OnEscapePressed", function(box)
		box:ClearFocus()
	end)
	copyScroll:SetScrollChild(editBox)
	copyScroll:Hide()
	self.copyScroll, self.editBox = copyScroll, editBox

	-- Bottom row.
	self.runButton = self:_button(frame, "Run", 90, function()
		local fn = self:_runFor(self.selected)
		if fn then
			fn()
		end
	end)
	self.copyButton = self:_button(frame, "Copy text", 110, function()
		self.copyMode = not self.copyMode
		self:Refresh()
		if self.copyMode then
			self.editBox:SetFocus()
			self.editBox:HighlightText()
		end
	end)
	self.runButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD + 4, PAD)
	self.copyButton:SetPoint("LEFT", self.runButton, "RIGHT", 4, 0)
end

-- Lay rows top to bottom in a scroll child, reusing row frames.
-- items: { text, indent?, onClick?, selected? }
function Window:_layout(pool, content, width, items)
	local y = 0
	for i, item in ipairs(items) do
		local row = pool[i]
		if not row then
			row = self.createFrame("Button", nil, content)
			row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			label:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -1)
			label:SetJustifyH("LEFT")
			label:SetJustifyV("TOP")
			label:SetWordWrap(true)
			row.label = label
			pool[i] = row
		end
		local indent = item.indent or 0
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", indent, -y)
		row.label:SetWidth(width - indent - 4)
		row.label:SetText(item.text)
		local height = math.max(ROW_HEIGHT, (row.label:GetStringHeight() or 0) + 3)
		row:SetSize(width - indent, height)
		row:SetScript("OnClick", item.onClick)
		row:EnableMouse(item.onClick ~= nil)
		if item.selected then
			row:LockHighlight()
		else
			row:UnlockHighlight()
		end
		row:Show()
		y = y + height
	end
	for i = #items + 1, #pool do
		pool[i]:Hide()
	end
	content:SetHeight(math.max(y, 1))
end

-- The function that runs a suite, following names that point at another suite.
function Window:_runFor(suite)
	local fn = suite and self.opts.run[suite]
	for _ = 1, 8 do
		if type(fn) ~= "string" then
			break
		end
		fn = self.opts.run[fn]
	end
	return type(fn) == "function" and fn or nil
end

function Window:_suites()
	local names, seen = {}, {}
	for _, name in ipairs(self.store:Suites()) do
		names[#names + 1], seen[name] = name, true
	end
	for name in pairs(self.opts.run) do
		if not seen[name] then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	return names
end

function Window:_toggle(key, default)
	local current = self.expanded[key]
	if current == nil then
		current = default
	end
	self.expanded[key] = not current
	self:Refresh()
end

function Window:_isExpanded(key, default)
	local v = self.expanded[key]
	if v == nil then
		return default
	end
	return v
end

-- A collapsible header row.
function Window:_group(items, key, default, label, indent)
	local open = self:_isExpanded(key, default)
	items[#items + 1] = {
		text = (open and "[-] " or "[+] ") .. label,
		indent = indent,
		onClick = function()
			self:_toggle(key, default)
		end,
	}
	return open
end

function Window:_detailItems(suite, entry, status)
	local items = {}
	if not entry then
		items[1] = { text = GREY .. "No results yet. Press Run.|r" }
		return items
	end
	local cases = entry.cases or {}

	-- Assertions, grouped by section in the order they ran.
	local sections, order = {}, {}
	for _, c in ipairs(cases) do
		local name = c.section or "Assertions"
		if not sections[name] then
			sections[name] = { ok = 0, bad = 0, skips = 0 }
			order[#order + 1] = name
		end
		local s = sections[name]
		s[#s + 1] = c
		if c.ok then
			s.ok = s.ok + 1
		elseif c.skip then
			s.skips = s.skips + 1
		else
			s.bad = s.bad + 1
		end
	end
	local lastSection = order[#order]
	for _, name in ipairs(order) do
		local s = sections[name]
		-- Open by default: a section with a failure, one that only skipped (to show why), or
		-- the one a live run is in.
		local allSkipped = s.skips > 0 and s.ok == 0 and s.bad == 0
		local default = s.bad > 0 or allSkipped or (status == "running" and name == lastSection)
		local icon = s.bad > 0 and ICON.fail or (allSkipped and STATUS_ICON.skipped or ICON.pass)
		local label = icon .. " " .. name .. "  " .. countText(s.ok, s.bad, s.skips)
		if self:_group(items, suite .. "\0" .. name, default, label, 0) then
			for _, c in ipairs(s) do
				local mark = c.skip and STATUS_ICON.none or (c.ok and ICON.pass or ICON.fail)
				items[#items + 1] = { text = mark .. " " .. c.name, indent = 18 }
				if c.skip then
					items[#items + 1] = { text = GREY .. "skipped: " .. c.skip .. "|r", indent = 36 }
				end
				if c.detail then
					items[#items + 1] = { text = RED .. c.detail .. "|r", indent = 36 }
				end
			end
		end
	end

	-- Results saved before cases were kept: only the failed list.
	if #cases == 0 then
		for _, line in ipairs(entry.failed or {}) do
			items[#items + 1] = { text = ICON.fail .. " " .. RED .. line .. "|r" }
		end
	end

	local notes = entry.notes or {}
	if #notes > 0 then
		if self:_group(items, suite .. "\0notes", #cases == 0, "Notes (" .. #notes .. ")", 0) then
			for _, line in ipairs(notes) do
				items[#items + 1] = { text = line, indent = 18 }
			end
		end
	end

	local history = entry.history or {}
	if #history > 0 then
		if self:_group(items, suite .. "\0history", false, "Earlier runs (" .. #history .. ")", 0) then
			for i, run in ipairs(history) do
				local runStatus = run.running and "unfinished"
					or ((run.failures or 0) > 0 and "fail")
					or (onlySkipped(run) and "skipped")
					or (run.successes and "pass")
					or "notes"
				local key = suite .. "\0history" .. i
				local hasFailed = run.failed and #run.failed > 0
				local label = STATUS_ICON[runStatus]
					.. " "
					.. (run.time or "?")
					.. "  "
					.. countText(run.successes, run.failures, skippedCount(run))
					.. GREY
					.. "  "
					.. tostring(run.addonVersion or "")
					.. "|r"
				if hasFailed then
					if self:_group(items, key, false, label, 18) then
						for _, line in ipairs(run.failed) do
							items[#items + 1] = { text = RED .. line .. "|r", indent = 36 }
						end
					end
				else
					items[#items + 1] = { text = label, indent = 18 }
				end
			end
		end
	end

	if #items == 0 then
		items[1] = { text = GREY .. "Nothing recorded.|r" }
	end
	return items
end

--- Redraw from the store.
function Window:Refresh()
	self:_ensure()
	self.pending = false
	local store = self.store
	local suites = self:_suites()
	if not self.selected or not (store:Get(self.selected) or self.opts.run[self.selected]) then
		self.selected = suites[1]
	end

	local listItems = {}
	for _, suite in ipairs(suites) do
		local entry = store:Get(suite)
		local status = suiteStatus(store, suite, entry)
		listItems[#listItems + 1] = {
			text = STATUS_ICON[status] .. " " .. suite .. "  " .. entryCountText(entry),
			selected = suite == self.selected,
			onClick = function()
				self.selected = suite
				self:Refresh()
			end,
		}
	end
	if #listItems == 0 then
		listItems[1] = { text = GREY .. "No suites yet.|r" }
	end
	self:_layout(self.listRows, self.listContent, LIST_WIDTH, listItems)

	local suite = self.selected
	local entry = suite and store:Get(suite)
	local status = suite and suiteStatus(store, suite, entry) or "none"

	self.copyButton:SetText(self.copyMode and "Show results" or "Copy text")
	self.runButton:SetEnabled(self:_runFor(suite) ~= nil)

	if self.copyMode then
		self.copyText = store:Format({ plain = true })
		self.editBox:SetText(self.copyText)
		self.copyScroll:Show()
		self.detailScroll:Hide()
		self.header:Hide()
		self.subHeader:Hide()
		self.bar:Hide()
		return
	end
	self.copyScroll:Hide()
	self.detailScroll:Show()
	self.header:Show()
	self.subHeader:Show()

	self.header:SetText((suite or "") .. "  " .. STATUS_TEXT[status] .. "  " .. entryCountText(entry))
	local meta = {}
	if entry then
		for _, key in ipairs({ "time", "addonVersion", "interface", "build" }) do
			if entry[key] ~= nil and entry[key] ~= "" then
				meta[#meta + 1] = tostring(entry[key])
			end
		end
	end
	self.subHeader:SetText(GREY .. table.concat(meta, "  -  ") .. "|r")

	if status == "running" then
		local done = entry and entry.cases and #entry.cases or 0
		local expected = store:Expected(suite)
		local total = math.max(expected or done, done, 1)
		self.bar:SetMinMaxValues(0, total)
		self.bar:SetValue(done)
		self.bar.text:SetText(expected and (done .. " / " .. expected) or (done .. " so far"))
		self.bar:Show()
	else
		self.bar:Hide()
	end

	self:_layout(self.detailRows, self.detailContent, self.detailWidth, self:_detailItems(suite or "", entry, status))
end

-- Many assertions can land in one frame during a run; redraw once after them.
function Window:_scheduleRefresh()
	if not self:IsShown() or self.pending then
		return
	end
	if C_Timer and C_Timer.After then
		self.pending = true
		C_Timer.After(0, function()
			self.pending = false
			if self:IsShown() then
				self:Refresh()
			end
		end)
	else
		self:Refresh()
	end
end

--- Select a suite in the window.
---@param suite string
function Window:Select(suite)
	self.selected = suite
	if self:IsShown() then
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

--- The text of the visible rows in the suite list ("list") or the detail pane ("detail").
--- For specs.
---@param pane "list"|"detail"
---@return string[]
function Window:_visibleText(pane)
	local out = {}
	for _, row in ipairs(pane == "list" and self.listRows or self.detailRows) do
		if row:IsShown() then
			out[#out + 1] = row.label:GetText()
		end
	end
	return out
end

return lib
