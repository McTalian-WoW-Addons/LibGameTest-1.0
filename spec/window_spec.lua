local lib

describe("Results window", function()
	local frames, root, store, timers, runner

	local fakeFrame
	local function fakeBase(kind, parent, template)
		local f = { kind = kind, parent = parent, template = template, shown = true, scripts = {}, points = {} }
		function f:SetText(t)
			self.text = t
		end
		function f:GetText()
			return self.text
		end
		function f:SetScript(name, fn)
			self.scripts[name] = fn
		end
		function f:SetPoint(...)
			self.points[#self.points + 1] = { ... }
		end
		function f:Show()
			self.shown = true
		end
		function f:Hide()
			self.shown = false
		end
		function f:IsShown()
			return self.shown
		end
		function f:SetEnabled(e)
			self.enabled = e
		end
		function f:SetFocus()
			self.focused = true
		end
		function f:HighlightText()
			self.highlighted = true
		end
		function f:SetMinMaxValues(lo, hi)
			self.min, self.max = lo, hi
		end
		function f:SetValue(v)
			self.value = v
		end
		function f:LockHighlight()
			self.locked = true
		end
		function f:UnlockHighlight()
			self.locked = false
		end
		function f:CreateFontString()
			return fakeBase("FontString", self)
		end
		setmetatable(f, {
			__index = function()
				return function() end
			end,
		})
		return f
	end
	fakeFrame = function(kind, _, parent, template)
		local f = fakeBase(kind, parent, template)
		if template == "BasicFrameTemplateWithInset" then
			f.TitleText = fakeBase("FontString", f)
		end
		frames[#frames + 1] = f
		return f
	end

	local function newWindow(opts)
		opts = opts or {}
		opts.createFrame = fakeFrame
		return lib:NewResultsWindow(store, opts)
	end

	local function flush()
		local pending = timers
		timers = {}
		for _, fn in ipairs(pending) do
			fn()
		end
	end

	local function joined(w, pane)
		return table.concat(w:_visibleText(pane), "\n")
	end

	local function row(w, pane, text)
		for _, r in ipairs(pane == "list" and w.listRows or w.detailRows) do
			if r:IsShown() and r.label:GetText():find(text, 1, true) then
				return r
			end
		end
	end

	before_each(function()
		lib = assert(loadfile("LibGameTest-1.0/LibGameTest-1.0.lua"))()
		frames, root, timers = {}, {}, {}
		_G.UIParent = {}
		_G.C_Timer = {
			After = function(_, fn)
				timers[#timers + 1] = fn
			end,
		}
		store = lib:NewResultsStore({
			root = function()
				return root
			end,
			printLine = function() end,
		})
		runner = lib:NewRunner(
			"Smoke",
			store:RunnerOptions({ printHeader = function() end, printLine = function() end, raiseError = function() end })
		)
	end)

	after_each(function()
		_G.UIParent, _G.C_Timer = nil, nil
	end)

	-- A Smoke run: section Globals passes twice, section Items has one failure.
	local function smokeRun(finish)
		runner:reset()
		store:Begin("Smoke")
		runner:section("Globals")
		runner:assertEqual(1, 1, "one")
		runner:assertEqual(2, 2, "two")
		runner:section("Items")
		runner:assertEqual("a", "b", "item name")
		if finish ~= false then
			runner:displayResults()
		end
	end

	it("needs a store", function()
		assert.has_error(function()
			lib:NewResultsWindow({})
		end)
	end)

	it("builds nothing until shown", function()
		newWindow()
		assert.equals(0, #frames)
	end)

	it("Toggle shows then hides; IsShown is false before anything was built", function()
		local w = newWindow()
		assert.is_false(w:IsShown())
		w:Toggle()
		assert.is_true(w:IsShown())
		w:Toggle()
		assert.is_false(w:IsShown())
	end)

	it("sets the title", function()
		local w = newWindow({ title = "My tests" })
		w:Show()
		assert.equals("My tests", w.frame.TitleText.text)
	end)

	it("lists suites with a marker and counts, including ones that only have a run handler", function()
		smokeRun()
		store:Record({ suite = "Alpha", successes = 4, failures = 0, failed = {} })
		local w = newWindow({ run = { Zeta = function() end } })
		w:Show()
		local list = w:_visibleText("list")
		assert.equals(3, #list)
		assert.matches("ReadyCheck%-Ready.- Alpha", list[1])
		assert.matches("ReadyCheck%-NotReady.- Smoke", list[2])
		assert.matches("2|r / |cffff4040" .. "1", list[2], 1, true)
		assert.matches("Zeta", list[3])
	end)

	it("shows the selected suite's sections; a failing section is open with the failure detail", function()
		smokeRun()
		local w = newWindow()
		w:Show()
		local detail = joined(w, "detail")
		assert.matches("[+] |T", detail, 1, true) -- Globals: all passed, closed
		assert.matches("[-] |T", detail, 1, true) -- Items: has a failure, open
		assert.matches("item name", detail, 1, true)
		assert.matches("expected b, got a", detail, 1, true)
		assert.is_nil(detail:find(" one", 1, true))
	end)

	it("clicking a section header opens and closes it", function()
		smokeRun()
		local w = newWindow()
		w:Show()
		row(w, "detail", "Globals").scripts.OnClick()
		assert.matches(" one", joined(w, "detail"), 1, true)
		row(w, "detail", "Globals").scripts.OnClick()
		assert.is_nil(joined(w, "detail"):find(" one", 1, true))
	end)

	it("header shows the status and run details", function()
		store = lib:NewResultsStore({
			root = function()
				return root
			end,
			addonVersion = "v9",
			printLine = function() end,
		})
		store:Begin("Smoke")
		store:Record({ suite = "Smoke", successes = 1, failures = 0, failed = {} })
		local w = newWindow()
		w:Show()
		assert.matches("Smoke  |cff33ff33Passed|r", w.header.text, 1, true)
		assert.matches("v9", w.subHeader.text, 1, true)
	end)

	it("clicking a suite selects it", function()
		smokeRun()
		store:Record({ suite = "Alpha", successes = 4, failures = 0, failed = {} })
		local w = newWindow({ followRuns = false })
		w:Show()
		row(w, "list", "Smoke").scripts.OnClick()
		assert.equals("Smoke", w.selected)
		assert.is_true(row(w, "list", "Smoke").locked)
		assert.is_false(row(w, "list", "Alpha").locked)
	end)

	describe("live run", function()
		it("follows the suite that begins and shows progress against the last run", function()
			store:Record({ suite = "Alpha", successes = 1, failures = 0, failed = {} })
			smokeRun()
			local w = newWindow()
			w:Show()
			w:Select("Alpha")
			runner:reset()
			store:Begin("Smoke")
			runner:section("Globals")
			runner:assertEqual(1, 1, "one")
			flush()
			assert.equals("Smoke", w.selected)
			assert.matches("Running", w.header.text, 1, true)
			assert.is_true(w.bar:IsShown())
			assert.equals(1, w.bar.value)
			assert.equals(3, w.bar.max)
			assert.equals("1 / 3", w.bar.text.text)
			assert.matches("ReadyCheck%-Waiting", w:_visibleText("list")[2])
			-- The section being run is open.
			assert.matches(" one", joined(w, "detail"), 1, true)
		end)

		it("redraws once per frame however many assertions land", function()
			local w = newWindow()
			w:Show()
			smokeRun(false)
			assert.equals(1, #timers)
			flush()
			assert.matches("item name", joined(w, "detail"), 1, true)
		end)

		it("hides the bar when the run records", function()
			local w = newWindow()
			w:Show()
			smokeRun()
			flush()
			assert.is_false(w.bar:IsShown())
			assert.matches("Failed", w.header.text, 1, true)
		end)

		it("shows a run that never recorded as did not finish after a reload", function()
			smokeRun(false)
			local reloaded = lib:NewResultsStore({
				root = function()
					return root
				end,
				printLine = function() end,
			})
			store = reloaded
			local w = newWindow()
			w:Show()
			assert.matches("Did not finish", w.header.text, 1, true)
		end)

		it("does not redraw while hidden", function()
			local w = newWindow()
			w:Show()
			w:Hide()
			store:Note("Live", "one")
			assert.equals(0, #timers)
		end)
	end)

	it("notes are open by default only for a suite without assertions", function()
		store:Note("Probe", "probe line")
		smokeRun()
		store:Note("Smoke", "smoke note")
		local w = newWindow({ followRuns = false })
		w:Show()
		w:Select("Probe")
		assert.matches("probe line", joined(w, "detail"), 1, true)
		w:Select("Smoke")
		local detail = joined(w, "detail")
		assert.matches("[+] Notes (1)", detail, 1, true)
		assert.is_nil(detail:find("smoke note", 1, true))
	end)

	it("lists earlier runs under a closed group that opens", function()
		smokeRun()
		smokeRun()
		local w = newWindow()
		w:Show()
		local header = row(w, "detail", "Earlier runs (1)")
		assert.is_truthy(header)
		header.scripts.OnClick()
		local rows = {}
		for _, r in ipairs(w.detailRows) do
			if r:IsShown() then
				rows[#rows + 1] = r
			end
		end
		local earlier = rows[#rows]
		assert.matches("^%[%+%] |T.-%d%d:%d%d:%d%d", earlier.label:GetText())
		earlier.scripts.OnClick()
		assert.matches("item name: expected b, got a", joined(w, "detail"), 1, true)
	end)

	it("shows the failed list for results saved before assertions were kept", function()
		root.Old = { time = "t", successes = 1, failures = 1, failed = { "x: expected 1, got 2" }, notes = {} }
		local w = newWindow()
		w:Show()
		assert.matches("x: expected 1, got 2", joined(w, "detail"), 1, true)
	end)

	it("the Run button runs the selected suite and is off for a suite without a handler", function()
		local ran
		store:Note("Probe", "p")
		local w = newWindow({
			run = {
				Smoke = function()
					ran = "Smoke"
				end,
			},
		})
		w:Show()
		w:Select("Probe")
		assert.is_false(w.runButton.enabled)
		w:Select("Smoke")
		assert.is_true(w.runButton.enabled)
		w.runButton.scripts.OnClick()
		assert.equals("Smoke", ran)
	end)

	it("a run entry can name another suite whose run produces it", function()
		local ran = 0
		store:Note("Smoke Test: Items", "x")
		local w = newWindow({
			run = {
				["Smoke Test"] = function()
					ran = ran + 1
				end,
				["Smoke Test: Items"] = "Smoke Test",
			},
		})
		w:Show()
		w:Select("Smoke Test: Items")
		assert.is_true(w.runButton.enabled)
		w.runButton.scripts.OnClick()
		assert.equals(1, ran)
	end)

	it("shows a skipped case with its reason and counts it as neither pass nor failure", function()
		store:Begin("Smoke")
		runner:section("Bank")
		runner:assertEqual(1, 1, "one")
		runner:skip("Bank: tabs", "no bank here")
		local w = newWindow()
		w:Show()
		local list = w:_visibleText("list")[1]
		assert.is_nil(list:find("/", list:find("Smoke", 1, true), true))
		local detail = joined(w, "detail")
		assert.matches("Bank: tabs", detail, 1, true)
		assert.matches("skipped: no bank here", detail, 1, true)
		assert.is_nil(detail:find("NotReady", 1, true))
	end)

	it("marks a run that only skipped as skipped, with the count and reasons", function()
		store:Begin("Smoke")
		runner:section("Bank")
		runner:skip("Bank: tabs", "no bank here")
		runner:displayResults()
		local w = newWindow()
		w:Show()
		assert.matches("Skipped|r", w.header.text, 1, true)
		assert.matches("1 skipped", w.header.text, 1, true)
		assert.is_nil(w:_visibleText("list")[1]:find("ReadyCheck", 1, true))
		assert.matches("1 skipped", w:_visibleText("list")[1], 1, true)
		local detail = joined(w, "detail")
		assert.matches("skipped: no bank here", detail, 1, true)
		assert.is_nil(detail:find("ReadyCheck", 1, true))

		-- And still as an earlier run, which keeps no case list.
		runner:reset()
		store:Begin("Smoke")
		runner:assertEqual(1, 1, "one")
		runner:displayResults()
		w:Refresh()
		row(w, "detail", "Earlier runs (1)").scripts.OnClick()
		local earlier = w:_visibleText("detail")
		assert.matches("1 skipped", earlier[#earlier], 1, true)
		assert.is_nil(earlier[#earlier]:find("ReadyCheck", 1, true))
	end)

	describe("note-only suites", function()
		it("Begin with notesOnly shows Notes only, not Running", function()
			local w = newWindow()
			w:Show()
			store:Begin("Probe", { notesOnly = true })
			store:Note("Probe", "line")
			flush()
			assert.matches("Notes only", w.header.text, 1, true)
			assert.is_false(w.bar:IsShown())
		end)

		it("shows Running until Finish, then Notes only, and never Did not finish after a reload", function()
			local w = newWindow()
			w:Show()
			store:Begin("Rows")
			store:Note("Rows", "audit line")
			flush()
			assert.matches("Running", w.header.text, 1, true)
			store:Finish("Rows")
			flush()
			assert.matches("Notes only", w.header.text, 1, true)
			store = lib:NewResultsStore({
				root = function()
					return root
				end,
			})
			local after = newWindow()
			after:Show()
			assert.matches("Notes only", after.header.text, 1, true)
		end)
	end)

	it("Copy text swaps in the plain-text results, selected for copying, and back", function()
		smokeRun()
		local w = newWindow()
		w:Show()
		w.copyButton.scripts.OnClick()
		assert.is_true(w.copyScroll:IsShown())
		assert.is_false(w.detailScroll:IsShown())
		assert.matches("== Smoke [FAIL] ==", w.editBox.text, 1, true)
		assert.is_nil(w.editBox.text:find("|c", 1, true))
		assert.is_true(w.editBox.highlighted)
		assert.equals("Show results", w.copyButton.text)
		local original = w.editBox.text
		w.editBox.text = "typed"
		w.editBox.scripts.OnTextChanged(w.editBox, true)
		assert.equals(original, w.editBox.text)
		w.copyButton.scripts.OnClick()
		assert.is_false(w.copyScroll:IsShown())
		assert.is_true(w.detailScroll:IsShown())
	end)
end)
