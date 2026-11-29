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
end)
