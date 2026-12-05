local lib

describe("Verify", function()
	local root, printed, notes, timers, store, verify, ran

	-- A fake C_Timer: nothing fires until `advance` moves the clock.
	local clock
	local function advance(seconds)
		local target = clock + seconds
		while true do
			local nextIndex
			for i, t in ipairs(timers) do
				if t.at <= target and (not nextIndex or t.at < timers[nextIndex].at) then
					nextIndex = i
				end
			end
			if not nextIndex then
				break
			end
			local t = table.remove(timers, nextIndex)
			clock = t.at
			t.fn()
		end
		clock = target
	end

	local function step(name, tags, extra)
		local s = {
			name = name,
			tags = tags,
			run = function()
				ran[#ran + 1] = name
			end,
		}
		for k, v in pairs(extra or {}) do
			s[k] = v
		end
		verify:Step(s)
	end

	local function threeSteps()
		step("Basics", { "core" })
		step("New thing", { "recent" })
		step("Money", { "money" })
	end

	local function output()
		return table.concat(printed, "\n")
	end

	before_each(function()
		lib = assert(loadfile("LibGameTest-1.0/LibGameTest-1.0.lua"))()
		root, printed, notes, timers, ran, clock = {}, {}, {}, {}, {}, 0
		_G.C_Timer = {
			After = function(seconds, fn)
				timers[#timers + 1] = { at = clock + seconds, fn = fn }
			end,
		}
		store = lib:NewResultsStore({
			root = function()
				return root
			end,
			printLine = function(t)
				notes[#notes + 1] = t
			end,
		})
		verify = lib:NewVerify(store, {
			printLine = function(t)
				printed[#printed + 1] = t
			end,
			printHeader = function() end,
		})
	end)

	after_each(function()
		_G.C_Timer = nil
	end)

	it("needs a store, and a step needs a name and a run function", function()
		assert.has_error(function()
			lib:NewVerify()
		end)
		assert.has_error(function()
			verify:Step({ run = function() end })
		end)
		assert.has_error(function()
			verify:Step({ name = "x" })
		end)
	end)

	describe("words", function()
		before_each(threeSteps)

		it("no words runs the steps with a default tag", function()
			assert.is_true(verify:Run(""))
			assert.same({ "Basics", "New thing" }, ran)
		end)

		it("defaultTags can be changed", function()
			verify = lib:NewVerify(store, {
				defaultTags = { "money" },
				printLine = function() end,
				printHeader = function() end,
			})
			threeSteps()
			verify:Run()
			assert.same({ "Money" }, ran)
		end)

		it("records a failure when the words pick no step", function()
			verify = lib:NewVerify(store, {
				defaultTags = { "none" },
				printLine = function() end,
				printHeader = function() end,
			})
			threeSteps()
			assert.is_true(verify:Run())
			assert.same({}, ran)
			assert.equals(0, root.Verify.successes)
			assert.equals(1, root.Verify.failures)
			assert.equals("Verify: at least one step is picked", root.Verify.cases[1].name)
			assert.matches("[FAIL]", store:Format(), 1, true)
			assert.is_nil(root.Verify.running)
		end)

		it("records the same failure when no step is registered", function()
			verify = lib:NewVerify(store, { printLine = function() end, printHeader = function() end })
			verify:Run("all")
			assert.equals(1, root.Verify.failures)
		end)

		it("list prints each step with its tags and runs nothing", function()
			assert.is_false(verify:Run("list"))
			assert.same({ "Basics [core]", "New thing [recent]", "Money [money]" }, printed)
			assert.same({}, ran)
			assert.same({}, root)
		end)

		it("all runs every step", function()
			verify:Run("all")
			assert.same({ "Basics", "New thing", "Money" }, ran)
		end)

		it("tags pick only the steps that carry them, whatever the case", function()
			verify:Run("  MONEY ")
			assert.same({ "Money" }, ran)
		end)

		it("takes the words as a list too", function()
			verify:Run({ "money", "core" })
			assert.same({ "Basics", "Money" }, ran)
		end)

		it("an unknown tag prints the known tags and runs nothing", function()
			assert.is_false(verify:Run("money nope"))
			assert.same({ "Unknown tag: nope. Known tags: core, money, recent" }, printed)
			assert.same({}, ran)
			assert.same({}, root)
		end)

		it("noreload is a flag, not a tag", function()
			assert.is_true(verify:Run("noreload"))
			assert.is_true(verify.noReload)
			assert.same({ "Basics", "New thing" }, ran)
			verify:Run("money")
			assert.is_false(verify.noReload)
		end)
	end)

	describe("saved results", function()
		it("holds the selection and a note of how much ran", function()
			threeSteps()
			verify:Run("money noreload")
			assert.same({
				words = { "money", "noreload" },
				tags = { "money" },
				ran = { "Money" },
				notRun = { "Basics", "New thing" },
				skipped = {},
				errored = {},
				timedOut = {},
			}, root.Verify.selection)
			assert.same({ "Verify ran 1 of 3 steps" }, root.Verify.notes)
			assert.is_nil(root.Verify.running)
		end)

		it("selection tags are the defaults for no words and empty for all", function()
			threeSteps()
			verify:Run()
			assert.same({ "core", "recent" }, root.Verify.selection.tags)
			verify:Run("all")
			assert.same({}, root.Verify.selection.tags)
			assert.same({}, root.Verify.selection.notRun)
		end)

		it("uses the suite name given", function()
			verify = lib:NewVerify(store, { suite = "Deck", printLine = function() end, printHeader = function() end })
			step("Basics", { "core" })
			verify:Run()
			assert.same({ "Basics" }, root.Deck.selection.ran)
		end)

		it("keeps checks as cases under the step's name, with counts", function()
			verify:Step({
				name = "Basics",
				tags = { "core" },
				run = function(ctx)
					ctx:check(1, 1, "Basics: one")
					ctx:isTrue(nil, "Basics: something")
					ctx:isTrue("yes", "Basics: truthy")
					ctx:note("a note")
				end,
			})
			verify:Run()
			assert.equals(2, root.Verify.successes)
			assert.equals(1, root.Verify.failures)
			assert.same({ section = "Basics", name = "Basics: one", ok = true }, root.Verify.cases[1])
			assert.is_false(root.Verify.cases[2].ok)
			assert.equals("a note", root.Verify.notes[1])
		end)

		it("records a skip with its reason and does not count it as a failure", function()
			verify:Step({
				name = "Bank",
				tags = { "core" },
				run = function(ctx)
					ctx:skip("Bank: tabs", "no bank here")
				end,
			})
			verify:Run()
			assert.same({ { section = "Bank", name = "Bank: tabs", skip = "no bank here" } }, root.Verify.cases)
			assert.same({ { name = "Bank: tabs", reason = "no bank here" } }, root.Verify.selection.skipped)
			assert.equals(0, root.Verify.failures)
			assert.equals(0, root.Verify.successes)
			assert.same({}, root.Verify.failed)
			assert.matches("Skipped: 1", output())
		end)

		it("a new run starts clean", function()
			local fail = true
			verify:Step({
				name = "Flaky",
				tags = { "core" },
				run = function(ctx)
					ctx:check(fail, false, "Flaky: value")
				end,
			})
			verify:Run()
			fail = false
			verify:Run()
			assert.equals(0, root.Verify.failures)
			assert.same({ "Flaky" }, root.Verify.selection.ran)
			assert.equals(1, root.Verify.history[1].failures)
			assert.same({ "Flaky" }, root.Verify.history[1].selection.ran)
		end)
	end)

	it("an erroring step is recorded and the run continues", function()
		step("Broken", { "core" }, {
			run = function()
				error("boom")
			end,
		})
		step("After", { "core" })
		verify:Run()
		assert.same({ "After" }, ran)
		assert.same({ "Broken", "After" }, root.Verify.selection.ran)
		assert.equals("Broken", root.Verify.selection.errored[1].name)
		assert.matches("boom", root.Verify.selection.errored[1].error)
		assert.equals(1, root.Verify.failures)
		assert.equals("Broken: runs without an error", root.Verify.cases[1].name)
	end)

	describe("undo", function()
		it("is restored after a step that errors, newest first", function()
			local defaults = { size = 10 }
			local settings = setmetatable({ color = "red" }, { __index = defaults })
			verify:Step({
				name = "Change",
				tags = { "core" },
				run = function(ctx)
					ctx.undo:set(settings, "color", "blue")
					ctx.undo:set(settings, "color", "green")
					ctx.undo:set(settings, "size", 99)
					error("boom")
				end,
			})
			verify:Run()
			assert.equals("red", settings.color)
			assert.is_nil(rawget(settings, "size"))
			assert.equals(10, settings.size)
		end)

		it("a restore that errors does not stop the others", function()
			local settings = { a = 1 }
			local locked = false
			local guarded = setmetatable({}, {
				__newindex = function()
					if locked then
						error("locked")
					end
				end,
			})
			verify:Step({
				name = "Change",
				tags = { "core" },
				run = function(ctx)
					ctx.undo:set(settings, "a", 2)
					ctx.undo:set(guarded, "b", 3)
					locked = true
				end,
			})
			verify:Run()
			assert.equals(1, settings.a)
			assert.matches("could not undo", root.Verify.notes[1])
		end)
	end)

	describe("async steps", function()
		local ctxSeen, settings

		local function asyncStep(name, extra)
			extra = extra or {}
			extra.async = true
			extra.run = extra.run
				or function(ctx)
					ctxSeen = ctx
					ctx.undo:set(settings, "on", true)
				end
			step(name, { "core" }, extra)
		end

		before_each(function()
			settings = {}
		end)

		it("waits for done, then undoes and goes on", function()
			asyncStep("Slow")
			step("After", { "core" })
			verify:Run()
			assert.same({}, ran)
			assert.is_true(root.Verify.running)
			ctxSeen:check(1, 1, "Slow: later")
			ctxSeen:done()
			ctxSeen:done()
			assert.is_nil(settings.on)
			advance(0)
			assert.same({ "After" }, ran)
			assert.is_nil(root.Verify.running)
			assert.equals(1, root.Verify.successes)
			advance(60)
			assert.same({}, root.Verify.selection.timedOut)
		end)

		it("done from a later callback starts the next step one tick later", function()
			asyncStep("Slow", {
				run = function(ctx)
					C_Timer.After(2, function()
						ctx:done()
						ran[#ran + 1] = "rest of the callback"
					end)
				end,
			})
			step("After", { "core" })
			verify:Run()
			local fire = table.remove(timers, 1) -- the step's own callback, registered before the timeout
			assert.equals(2, fire.at)
			clock = fire.at
			fire.fn()
			assert.same({ "rest of the callback" }, ran)
			advance(0)
			assert.same({ "rest of the callback", "After" }, ran)
		end)

		it("done called inside run ends the step at once", function()
			asyncStep("Quick", {
				run = function(ctx)
					ctx:done()
				end,
			})
			step("After", { "core" })
			verify:Run()
			assert.same({ "After" }, ran)
			assert.is_nil(root.Verify.running)
		end)

		it("an error in run ends the step without waiting", function()
			asyncStep("Broken", {
				run = function()
					error("boom")
				end,
			})
			step("After", { "core" })
			verify:Run()
			assert.same({ "After" }, ran)
		end)

		it("times out after `timeout` seconds and the run continues", function()
			asyncStep("Stuck", { timeout = 5 })
			step("After", { "core" })
			verify:Run()
			advance(4)
			assert.same({}, ran)
			advance(1)
			assert.same({ "After" }, ran)
			assert.same({ "Stuck" }, root.Verify.selection.timedOut)
			assert.equals(1, root.Verify.failures)
			assert.is_nil(settings.on)
			assert.is_nil(root.Verify.running)
		end)

		it("defaults to 25 seconds", function()
			asyncStep("Stuck")
			verify:Run()
			advance(24)
			assert.same({}, root.Verify.selection.timedOut)
			advance(1)
			assert.same({ "Stuck" }, root.Verify.selection.timedOut)
		end)

		it("ignores a context after its step ended", function()
			asyncStep("Stuck", { timeout = 1 })
			verify:Run()
			advance(1)
			ctxSeen:check(1, 1, "Stuck: late")
			ctxSeen:skip("Stuck: late skip", "late")
			ctxSeen:note("late")
			ctxSeen.undo:set(settings, "on", "late")
			ctxSeen:done()
			assert.is_nil(settings.on)
			assert.equals(1, #root.Verify.cases)
			assert.same({}, root.Verify.selection.skipped)
			assert.same({ "Verify ran 1 of 1 steps" }, root.Verify.notes)
		end)

		it("will not start a second run while one is going", function()
			asyncStep("Slow")
			verify:Run()
			assert.is_false(verify:Run())
			assert.same({ "Verify is already running." }, printed)
			ctxSeen:done()
			advance(0)
			assert.is_true(verify:Run())
		end)
	end)

	it("runs even while the saved variables are not ready", function()
		local notReady = lib:NewResultsStore({
			root = function()
				return nil
			end,
			printLine = function() end,
		})
		verify = lib:NewVerify(notReady, { printLine = function() end, printHeader = function() end })
		step("Basics", { "core" })
		assert.has_no.errors(function()
			verify:Run()
		end)
		assert.same({ "Basics" }, ran)
		assert.same({ "Basics" }, verify.selection.ran)
	end)
end)
