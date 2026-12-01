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

		it("does not archive an empty run", function()
			store:Begin("Smoke")
			store:Begin("Smoke")
			assert.is_nil(root.Smoke.history)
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
