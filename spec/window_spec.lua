local lib

describe("Results window", function()
	local frames, root, store, timers

	local function fakeFrame(kind, _, parent, template)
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
		function f:SetFocus()
			self.focused = true
		end
		function f:HighlightText()
			self.highlighted = true
		end
		if template == "BasicFrameTemplateWithInset" then
			f.TitleText = fakeFrame("FontString")
			frames[#frames] = nil
		end
		setmetatable(f, {
			__index = function()
				return function() end
			end,
		})
		frames[#frames + 1] = f
		return f
	end

	local function find(kind, text)
		for _, f in ipairs(frames) do
			if f.kind == kind and (text == nil or f.text == text) then
				return f
			end
		end
	end

	local function newWindow(opts)
		opts = opts or {}
		opts.createFrame = fakeFrame
		return lib:NewResultsWindow(store, opts)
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
	end)

	after_each(function()
		_G.UIParent, _G.C_Timer = nil, nil
	end)

	local function flush()
		local pending = timers
		timers = {}
		for _, fn in ipairs(pending) do
			fn()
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

	it("shows the store as plain text with a title", function()
		store:Record({ suite = "Smoke", successes = 3, failures = 0, failed = {} })
		store:Note("Smoke", "|cff00ff00green|r")
		local w = newWindow({ title = "My tests" })
		w:Show()
		assert.is_true(w:IsShown())
		assert.equals("My tests", find("Frame").TitleText.text)
		local text = find("EditBox").text
		assert.matches("== Smoke [PASS] ==", text, 1, true)
		assert.matches("  green", text, 1, true)
	end)

	it("Toggle shows then hides", function()
		local w = newWindow()
		w:Toggle()
		assert.is_true(w:IsShown())
		w:Toggle()
		assert.is_false(w:IsShown())
	end)

	it("IsShown is false before anything was built", function()
		assert.is_false(newWindow():IsShown())
	end)

	it("the notes button hides and shows notes", function()
		store:Note("Smoke", "a note")
		local w = newWindow()
		w:Show()
		local button = find("Button", "Hide notes")
		button.scripts.OnClick()
		assert.is_nil(find("EditBox").text:find("a note", 1, true))
		assert.equals("Show notes", button.text)
		button.scripts.OnClick()
		assert.matches("a note", find("EditBox").text, 1, true)
	end)

	it("the history button hides and shows history", function()
		store:Note("Smoke", "first")
		store:Begin("Smoke")
		local w = newWindow({ history = false })
		w:Show()
		assert.is_nil(find("EditBox").text:find("History:", 1, true))
		find("Button", "Show history").scripts.OnClick()
		assert.matches("History:", find("EditBox").text, 1, true)
	end)

	it("Select all focuses and highlights the text for copying", function()
		local w = newWindow()
		w:Show()
		find("Button", "Select all").scripts.OnClick()
		local box = find("EditBox")
		assert.is_true(box.focused)
		assert.is_true(box.highlighted)
	end)

	it("typing into the box puts the text back", function()
		store:Note("Smoke", "kept")
		local w = newWindow()
		w:Show()
		local box = find("EditBox")
		local original = box.text
		box.text = "typed"
		box.scripts.OnTextChanged(box, true)
		assert.equals(original, box.text)
	end)

	it("adds a button per run spec that calls its handler", function()
		local ran = false
		local w = newWindow({
			run = {
				{
					"Smoke",
					function()
						ran = true
					end,
				},
			},
		})
		w:Show()
		find("Button", "Smoke").scripts.OnClick()
		assert.is_true(ran)
	end)

	it("redraws once per frame while a run records", function()
		local w = newWindow()
		w:Show()
		store:Begin("Live")
		store:Note("Live", "one")
		store:Note("Live", "two")
		assert.equals(1, #timers)
		flush()
		assert.matches("two", find("EditBox").text, 1, true)
	end)

	it("does not redraw while hidden", function()
		local w = newWindow()
		w:Show()
		w:Hide()
		store:Note("Live", "one")
		assert.equals(0, #timers)
	end)
end)
