local lib

describe("Debug buttons", function()
	local frames, reloaded

	local function fakeFrame(kind)
		local f = { kind = kind, shown = true, scripts = {}, events = {}, points = {} }
		function f:SetSize() end
		function f:SetText(t)
			self.text = t
		end
		function f:SetFrameStrata() end
		function f:SetMovable() end
		function f:EnableMouse() end
		function f:RegisterForDrag() end
		function f:StartMoving() end
		function f:StopMovingOrSizing() end
		function f:SetScript(name, fn)
			self.scripts[name] = fn
		end
		function f:SetPoint(...)
			self.points[#self.points + 1] = { ... }
		end
		function f:Hide()
			self.shown = false
		end
		function f:SetShown(s)
			self.shown = s
		end
		function f:IsShown()
			return self.shown
		end
		function f:RegisterEvent(event)
			self.events[event] = true
		end
		frames[#frames + 1] = f
		return f
	end

	local function create(kind)
		return fakeFrame(kind)
	end

	local function buttonFrames()
		local out = {}
		for _, f in ipairs(frames) do
			if f.kind == "Button" then
				out[#out + 1] = f
			end
		end
		return out
	end

	local function eventFrame()
		for _, f in ipairs(frames) do
			if f.kind == "Frame" then
				return f
			end
		end
	end

	before_each(function()
		lib = assert(loadfile("LibGameTest-1.0/LibGameTest-1.0.lua"))()
		frames, reloaded = {}, false
		_G.UIParent = {}
		_G.ReloadUI = function()
			reloaded = true
		end
	end)

	after_each(function()
		_G.UIParent, _G.ReloadUI, _G.GetUnitSpeed = nil, nil, nil
	end)

	local function noop() end

	it("builds the buttons on first use, top to bottom, with Reload UI last", function()
		local b = lib:NewDebugButtons({ { "One", noop }, { "Two", noop } }, { createFrame = create, autoShowAfterReload = false })
		assert.equals(0, #buttonFrames())
		b:Show()
		local labels = {}
		for _, f in ipairs(buttonFrames()) do
			labels[#labels + 1] = f.text
		end
		assert.same({ "One", "Two", "Reload UI" }, labels)
	end)

	it("anchors each button under the previous one", function()
		local b = lib:NewDebugButtons({ { "One", noop }, { "Two", noop } }, { createFrame = create, autoShowAfterReload = false })
		b:Show()
		local buttons = buttonFrames()
		assert.equals("CENTER", buttons[1].points[1][1])
		assert.equals(buttons[1], buttons[2].points[1][2])
		assert.equals("BOTTOM", buttons[2].points[1][3])
	end)

	it("can leave out the reload button", function()
		local b = lib:NewDebugButtons({ { "One", noop } }, { createFrame = create, autoShowAfterReload = false, reload = false })
		b:Show()
		assert.equals(1, #buttonFrames())
	end)

	it("the reload button reloads the interface", function()
		local b = lib:NewDebugButtons({ { "One", noop } }, { createFrame = create, autoShowAfterReload = false })
		b:Show()
		local buttons = buttonFrames()
		buttons[#buttons].scripts.OnClick()
		assert.is_true(reloaded)
	end)

	it("a spec's handler runs when its button is clicked", function()
		local clicked = false
		local b = lib:NewDebugButtons({
			{
				"Run",
				function()
					clicked = true
				end,
			},
		}, { createFrame = create, autoShowAfterReload = false })
		b:Show()
		buttonFrames()[1].scripts.OnClick()
		assert.is_true(clicked)
	end)

	it("Toggle shows then hides", function()
		local b = lib:NewDebugButtons({ { "One", noop } }, { createFrame = create, autoShowAfterReload = false })
		b:Toggle()
		assert.is_true(b:IsShown())
		b:Toggle()
		assert.is_false(b:IsShown())
	end)

	it("IsShown is false before anything was built", function()
		local b = lib:NewDebugButtons({ { "One", noop } }, { createFrame = create, autoShowAfterReload = false })
		assert.is_false(b:IsShown())
	end)

	describe("after a reload", function()
		local b

		before_each(function()
			b = lib:NewDebugButtons({ { "One", noop } }, { createFrame = create })
		end)

		it("shows the buttons when the world loads from a reload", function()
			eventFrame().scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD", false, true)
			assert.is_true(b:IsShown())
		end)

		it("stays hidden on a fresh login", function()
			eventFrame().scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD", true, false)
			assert.is_false(b:IsShown())
		end)

		it("hides when the character starts moving", function()
			local ef = eventFrame()
			ef.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD", false, true)
			ef.scripts.OnEvent(nil, "PLAYER_STARTED_MOVING")
			assert.is_false(b:IsShown())
		end)

		it("buttons shown with Show are not hidden by movement", function()
			local ef = eventFrame()
			b:Show()
			ef.scripts.OnEvent(nil, "PLAYER_STARTED_MOVING")
			assert.is_true(b:IsShown())
		end)

		it("listens for movement when the client has the event", function()
			assert.is_true(eventFrame().events.PLAYER_STARTED_MOVING)
		end)
	end)

	it("falls back to watching speed when the client lacks the movement event", function()
		local function noMovementEvent(kind)
			local f = fakeFrame(kind)
			f.RegisterEvent = function(self, event)
				if event == "PLAYER_STARTED_MOVING" then
					error("unknown event")
				end
				self.events[event] = true
			end
			return f
		end
		_G.GetUnitSpeed = function()
			return 7
		end
		local b = lib:NewDebugButtons({ { "One", noop } }, { createFrame = noMovementEvent })
		local ef = eventFrame()
		assert.is_nil(ef.events.PLAYER_STARTED_MOVING)
		ef.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD", false, true)
		assert.is_true(b:IsShown())
		ef.scripts.OnUpdate()
		assert.is_false(b:IsShown())
	end)

	it("does not listen for anything when autoShowAfterReload is off", function()
		lib:NewDebugButtons({ { "One", noop } }, { createFrame = create, autoShowAfterReload = false })
		assert.is_nil(eventFrame())
	end)
end)
