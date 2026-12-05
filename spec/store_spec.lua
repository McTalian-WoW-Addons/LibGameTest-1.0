local lib

describe("Results store", function()
	local root, printed, store

	before_each(function()
		lib = assert(loadfile("LibGameTest-1.0/LibGameTest-1.0.lua"))()
		root, printed = {}, {}
		store = lib:NewResultsStore({
			root = function()
				return root
			end,
			addonVersion = "v1.2.3",
			printLine = function(t)
				printed[#printed + 1] = t
			end,
			maxNotes = 3,
		})
	end)

	after_each(function()
		_G.GetBuildInfo = nil
	end)

	it("requires a root function", function()
		assert.has_error(function()
			lib:NewResultsStore({})
		end)
	end)

	it("Begin starts a suite entry with metadata and no notes", function()
		_G.GetBuildInfo = function()
			return "1.15.9", "70576", "Oct 26 2026", 11509
		end
		store:Begin("Smoke")
		assert.equals("v1.2.3", root.Smoke.addonVersion)
		assert.equals(11509, root.Smoke.interface)
		assert.equals("70576", root.Smoke.build)
		assert.same({}, root.Smoke.notes)
		assert.matches("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$", root.Smoke.time)
	end)

	it("Begin resets an existing entry", function()
		store:Begin("Smoke")
		store:Note("Smoke", "old")
		store:Begin("Smoke")
		assert.same({}, root.Smoke.notes)
	end)

	it("addonVersion can be a function", function()
		local s = lib:NewResultsStore({
			root = function()
				return root
			end,
			addonVersion = function()
				return "dynamic"
			end,
			printLine = function() end,
		})
		s:Begin("S")
		assert.equals("dynamic", root.S.addonVersion)
	end)

	it("Note prints the line and keeps it", function()
		store:Note("Smoke", "hello")
		assert.same({ "hello" }, printed)
		assert.same({ "hello" }, root.Smoke.notes)
	end)

	it("Note stops keeping lines at maxNotes but still prints", function()
		for i = 1, 5 do
			store:Note("Smoke", "line " .. i)
		end
		assert.equals(3, #root.Smoke.notes)
		assert.equals(5, #printed)
	end)

	it("Emitter notes lines for one suite", function()
		local emit = store:Emitter("Probe")
		emit("a")
		emit("b")
		assert.same({ "a", "b" }, root.Probe.notes)
	end)

	it("Record saves counts and failed assertions without losing notes", function()
		store:Note("Smoke", "kept")
		store:Record({ suite = "Smoke", successes = 9, failures = 1, failed = { "x: expected 1, got 2" } })
		assert.equals(9, root.Smoke.successes)
		assert.equals(1, root.Smoke.failures)
		assert.same({ "x: expected 1, got 2" }, root.Smoke.failed)
		assert.same({ "kept" }, root.Smoke.notes)
	end)

	it("does nothing while the saved variables are not ready", function()
		local notReady = lib:NewResultsStore({
			root = function()
				return nil
			end,
			printLine = function(t)
				printed[#printed + 1] = t
			end,
		})
		assert.has_no.errors(function()
			notReady:Begin("S")
			notReady:Note("S", "still printed")
			notReady:Record({ suite = "S", successes = 1, failures = 0, failed = {} })
		end)
		assert.same({ "still printed" }, printed)
	end)

	it("RunnerOptions wires a runner to the store and keeps other options", function()
		local raised
		local opts = store:RunnerOptions({
			printHeader = function() end,
			printLine = function() end,
			raiseError = function(m)
				raised = m
			end,
		})
		local runner = lib:NewRunner("Smoke", opts)
		runner:assertEqual(1, 2, "bad")
		runner:displayResults()
		assert.equals(1, root.Smoke.failures)
		assert.is_truthy(raised)
	end)
	describe("history", function()
		local clock

		local function newStore(opts)
			opts = opts or {}
			opts.root = function()
				return root
			end
			opts.printLine = function() end
			return lib:NewResultsStore(opts)
		end

		before_each(function()
			clock = 1000
			_G.time = function()
				return clock
			end
		end)

		after_each(function()
			_G.time = nil
		end)

		local function run(s, suite, successes, failures)
			s:Begin(suite)
			s:Note(suite, "note " .. successes)
			s:Record({ suite = suite, successes = successes, failures = failures, failed = {} })
			clock = clock + 60
		end

		it("Begin stamps the entry with a numeric timestamp", function()
			store:Begin("Smoke")
			assert.equals(1000, root.Smoke.timestamp)
		end)

		it("a first run has no history", function()
			run(store, "Smoke", 1, 0)
			assert.is_nil(root.Smoke.history)
		end)

		it("Begin moves the previous run to the front of the history", function()
			run(store, "Smoke", 1, 0)
			run(store, "Smoke", 2, 0)
			store:Begin("Smoke")
			assert.equals(2, #root.Smoke.history)
			assert.equals(2, root.Smoke.history[1].successes)
			assert.equals(1, root.Smoke.history[2].successes)
			assert.same({ "note 2" }, root.Smoke.history[1].notes)
			assert.equals(1060, root.Smoke.history[1].timestamp)
		end)

		it("keeps the latest run in the saved shape", function()
			run(store, "Smoke", 1, 0)
			store:Begin("Smoke")
			store:Record({ suite = "Smoke", successes = 5, failures = 1, failed = { "x" } })
			assert.equals(5, root.Smoke.successes)
			assert.same({ "x" }, root.Smoke.failed)
			assert.same({}, root.Smoke.notes)
		end)

		it("history items do not nest history", function()
			run(store, "Smoke", 1, 0)
			run(store, "Smoke", 2, 0)
			store:Begin("Smoke")
			assert.is_nil(root.Smoke.history[1].history)
		end)

		it("does not archive an entry with nothing in it", function()
			root.Smoke = { time = "t", notes = {} }
			store:Begin("Smoke")
			assert.is_nil(root.Smoke.history)
		end)

		it("archives a run that never recorded, still marked running", function()
			store:Begin("Smoke")
			store:Begin("Smoke")
			assert.is_true(root.Smoke.history[1].running)
		end)

		it("history items drop the case list and keep how many cases there were", function()
			store:Begin("Smoke")
			store:Case("Smoke", { name = "a", ok = true })
			store:Case("Smoke", { name = "b", ok = false, detail = "d" })
			store:Begin("Smoke")
			assert.is_nil(root.Smoke.history[1].cases)
			assert.equals(2, root.Smoke.history[1].caseCount)
			assert.equals(2, store:Expected("Smoke"))
		end)

		it("keeps at most maxHistory earlier runs", function()
			local s = newStore({ maxHistory = 3 })
			for i = 1, 6 do
				run(s, "Smoke", i, 0)
			end
			s:Begin("Smoke")
			assert.equals(3, #root.Smoke.history)
			assert.equals(6, root.Smoke.history[1].successes)
			assert.equals(4, root.Smoke.history[3].successes)
		end)

		it("defaults to ten earlier runs", function()
			for i = 1, 15 do
				run(store, "Smoke", i, 0)
			end
			store:Begin("Smoke")
			assert.equals(10, #root.Smoke.history)
		end)

		it("maxHistory 0 keeps no history", function()
			local s = newStore({ maxHistory = 0 })
			run(s, "Smoke", 1, 0)
			s:Begin("Smoke")
			assert.is_nil(root.Smoke.history)
		end)

		it("drops runs older than maxHistoryAge", function()
			local s = newStore({ maxHistoryAge = 100 })
			run(s, "Smoke", 1, 0) -- at 1000
			run(s, "Smoke", 2, 0) -- at 1060
			clock = 1150
			s:Begin("Smoke")
			assert.equals(1, #root.Smoke.history)
			assert.equals(2, root.Smoke.history[1].successes)
		end)

		it("keeps runs from an older saved file that have no timestamp", function()
			root.Smoke = { time = "old", successes = 3, failures = 0, notes = {} }
			local s = newStore({ maxHistoryAge = 1 })
			clock = 99999
			s:Begin("Smoke")
			assert.equals(3, root.Smoke.history[1].successes)
		end)

		it("older runs keep only historyNotes note lines", function()
			local s = newStore({ historyNotes = 2 })
			s:Begin("Smoke")
			for i = 1, 5 do
				s:Note("Smoke", "line " .. i)
			end
			s:Begin("Smoke")
			assert.same({ "line 1", "line 2" }, root.Smoke.history[1].notes)
		end)

		it("each suite has its own history", function()
			run(store, "A", 1, 0)
			run(store, "B", 2, 0)
			store:Begin("A")
			assert.equals(1, #root.A.history)
			assert.is_nil(root.B.history)
		end)
	end)

	describe("reading", function()
		it("Suites lists suite names sorted", function()
			store:Begin("Zeta")
			store:Begin("Alpha")
			assert.same({ "Alpha", "Zeta" }, store:Suites())
		end)

		it("Suites is empty while the saved variables are not ready", function()
			local s = lib:NewResultsStore({
				root = function()
					return nil
				end,
			})
			assert.same({}, s:Suites())
			assert.is_nil(s:Get("x"))
		end)

		it("Get returns the latest run", function()
			store:Record({ suite = "Smoke", successes = 1, failures = 0, failed = {} })
			assert.equals(1, store:Get("Smoke").successes)
		end)

		it("OnChange is called after Begin, Note and Record", function()
			local seen = {}
			store:OnChange(function(suite)
				seen[#seen + 1] = suite
			end)
			store:Begin("S")
			store:Note("S", "n")
			store:Record({ suite = "S", successes = 1, failures = 0, failed = {} })
			assert.same({ "S", "S", "S" }, seen)
		end)
	end)

	describe("cases and run state", function()
		local runner

		before_each(function()
			runner = lib:NewRunner(
				"Smoke",
				store:RunnerOptions({ printHeader = function() end, printLine = function() end, raiseError = function() end })
			)
		end)

		it("a runner wired by RunnerOptions keeps each assertion in order with its section", function()
			store:Begin("Smoke")
			runner:section("Globals")
			runner:assertEqual(1, 1, "one")
			runner:section("Items")
			runner:assertEqual("a", "b", "name")
			assert.same({
				{ section = "Globals", name = "one", ok = true },
				{ section = "Items", name = "name", ok = false, detail = "expected b, got a" },
			}, root.Smoke.cases)
		end)

		it("a repeated assertion name replaces the earlier case", function()
			store:Begin("Smoke")
			runner:assertEqual(1, 2, "same")
			runner:assertEqual(1, 1, "same")
			assert.equals(1, #root.Smoke.cases)
			assert.is_true(root.Smoke.cases[1].ok)
		end)

		it("Begin clears the cases of the previous run", function()
			store:Begin("Smoke")
			runner:assertEqual(1, 1, "one")
			store:Begin("Smoke")
			assert.same({}, root.Smoke.cases)
			runner:assertEqual(1, 1, "one")
			assert.equals(1, #root.Smoke.cases)
		end)

		it("keeps at most maxCases cases", function()
			local s = lib:NewResultsStore({
				root = function()
					return root
				end,
				printLine = function() end,
				maxCases = 2,
			})
			for i = 1, 4 do
				s:Case("S", { name = "c" .. i, ok = true })
			end
			assert.equals(2, #root.S.cases)
		end)

		it("Begin marks the suite running and Record clears it", function()
			store:Begin("Smoke")
			assert.is_true(root.Smoke.running)
			assert.is_true(store:IsRunning("Smoke"))
			runner:assertEqual(1, 1, "one")
			runner:displayResults()
			assert.is_nil(root.Smoke.running)
			assert.is_false(store:IsRunning("Smoke"))
		end)

		it("a store made after a reload does not think an unfinished run is still going", function()
			store:Begin("Smoke")
			local reloaded = lib:NewResultsStore({
				root = function()
					return root
				end,
			})
			assert.is_false(reloaded:IsRunning("Smoke"))
			assert.matches("[DID NOT FINISH]", reloaded:Format(), 1, true)
		end)

		describe("note-only suites", function()
			local function statusAfterReload()
				local reloaded = lib:NewResultsStore({
					root = function()
						return root
					end,
				})
				return reloaded:Format():match("%[(.-)%]")
			end

			it("Begin with notesOnly never counts as running", function()
				store:Begin("Probe", { notesOnly = true })
				store:Note("Probe", "line")
				assert.is_nil(root.Probe.running)
				assert.is_false(store:IsRunning("Probe"))
				assert.equals("NOTES", statusAfterReload())
			end)

			it("Begin with notesOnly still moves the previous run to history and clears notes", function()
				store:Begin("Probe", { notesOnly = true })
				store:Note("Probe", "old")
				store:Begin("Probe", { notesOnly = true })
				assert.same({}, root.Probe.notes)
				assert.same({ "old" }, root.Probe.history[1].notes)
				assert.is_nil(root.Probe.history[1].running)
			end)

			it("Finish ends a note-only run without counts", function()
				store:Begin("Probe")
				store:Note("Probe", "line")
				assert.is_true(store:IsRunning("Probe"))
				store:Finish("Probe")
				assert.is_nil(root.Probe.running)
				assert.is_false(store:IsRunning("Probe"))
				assert.is_nil(root.Probe.successes)
				assert.same({ "line" }, root.Probe.notes)
				assert.equals("NOTES", statusAfterReload())
			end)

			it("Finish tells listeners, like Record", function()
				local kinds = {}
				store:Begin("Probe")
				store:OnChange(function(_, kind)
					kinds[#kinds + 1] = kind
				end)
				store:Finish("Probe")
				assert.same({ "record" }, kinds)
			end)

			it("Finish does nothing while the saved variables are not ready", function()
				local s = lib:NewResultsStore({
					root = function()
						return nil
					end,
				})
				assert.has_no.errors(function()
					s:Finish("Probe")
				end)
			end)

			it("a runner's suite still ends with Record", function()
				store:Begin("Smoke")
				runner:assertEqual(1, 1, "one")
				runner:displayResults()
				assert.equals("PASS", statusAfterReload())
			end)
		end)

		it("RunnerOptions still calls a record and onCase passed in", function()
			local recorded, cased
			local r = lib:NewRunner(
				"Smoke",
				store:RunnerOptions({
					printHeader = function() end,
					printLine = function() end,
					raiseError = function() end,
					record = function(result)
						recorded = result.successes
					end,
					onCase = function(case)
						cased = case.name
					end,
				})
			)
			store:Begin("Smoke")
			r:assertEqual(1, 1, "one")
			r:displayResults()
			assert.equals("one", cased)
			assert.equals(1, recorded)
			assert.equals(1, root.Smoke.successes)
			assert.equals(1, #root.Smoke.cases)
		end)

		it("OnChange passes the kind of change", function()
			local kinds = {}
			store:OnChange(function(_, kind)
				kinds[#kinds + 1] = kind
			end)
			store:Begin("Smoke")
			runner:assertEqual(1, 1, "one")
			store:Note("Smoke", "n")
			runner:displayResults()
			assert.same({ "begin", "case", "note", "record" }, kinds)
		end)
	end)

	describe("Format", function()
		it("says so when there are no results", function()
			assert.equals("No results yet.", store:Format())
		end)

		it("lists each suite with its mark, counts, failures and notes", function()
			store:Begin("Smoke")
			store:Note("Smoke", "a note")
			store:Record({ suite = "Smoke", successes = 2, failures = 1, failed = { "bad: expected 1, got 2" } })
			store:Note("Probe", "probe line")
			local text = store:Format()
			assert.matches("== Probe %[NOTES%] ==", text)
			assert.matches("== Smoke %[FAIL%] ==", text)
			assert.matches("2 passed, 1 failed  %(v1%.2%.3%)", text)
			assert.matches("  x bad: expected 1, got 2", text, 1, true)
			assert.matches("  a note", text, 1, true)
			assert.is_true(text:find("Probe", 1, true) < text:find("Smoke", 1, true))
		end)

		it("marks a passing suite PASS", function()
			store:Record({ suite = "Smoke", successes = 2, failures = 0, failed = {} })
			assert.matches("%[PASS%]", store:Format())
		end)

		it("can leave out notes and history", function()
			store:Begin("Smoke")
			store:Note("Smoke", "a note")
			store:Begin("Smoke")
			store:Note("Smoke", "second")
			local full = store:Format()
			assert.matches("History:", full)
			local bare = store:Format({ notes = false, history = false })
			assert.is_nil(bare:find("second", 1, true))
			assert.is_nil(bare:find("History:", 1, true))
		end)

		it("marks a run that only skipped SKIPPED, with the count and each reason", function()
			store:Begin("S")
			store:Case("S", { name = "Bank: tabs", skip = "no bank here" })
			store:Record({ suite = "S", successes = 0, failures = 0, failed = {} })
			local text = store:Format({ notes = false })
			assert.matches("== S [SKIPPED] ==", text, 1, true)
			assert.matches("0 passed, 0 failed, 1 skipped", text, 1, true)
			assert.matches("  - Bank: tabs: skipped, no bank here", text, 1, true)
			store:Begin("S")
			assert.equals(1, root.S.history[1].skipCount)
			assert.matches("    .-0 passed, 0 failed, 1 skipped", store:Format())
		end)

		it("a run with passes and skips is PASS and still counts the skips", function()
			store:Begin("S")
			store:Case("S", { name = "Bank: tabs", skip = "no bank here" })
			store:Record({ suite = "S", successes = 1, failures = 0, failed = {} })
			local text = store:Format()
			assert.matches("== S [PASS] ==", text, 1, true)
			assert.matches("1 passed, 0 failed, 1 skipped", text, 1, true)
		end)

		it("can limit to some suites", function()
			store:Note("A", "a")
			store:Note("B", "b")
			local text = store:Format({ suites = { "B" } })
			assert.is_nil(text:find("== A", 1, true))
			assert.matches("== B", text)
		end)

		it("plain strips colors and links", function()
			store:Note("S", "|cff00ff00ok|r |cffffffff|Hitem:25::::|h[Worn Shortsword]|h|r")
			local text = store:Format({ plain = true })
			assert.matches("  ok [Worn Shortsword]", text, 1, true)
		end)
	end)
end)
