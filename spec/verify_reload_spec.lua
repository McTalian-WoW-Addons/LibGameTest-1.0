local lib

describe("Verify reload prompt", function()
	local frames, templates, reloads, popups, printed, timers, store, verify

	local function fakeRegion(kind)
		local f = { kind = kind, shown = true, scripts = {} }
		function f:SetSize() end
		function f:SetWidth() end
		function f:SetPoint() end
		function f:EnableMouse(enabled)
			self.mouse = enabled
		end
		function f:SetFrameStrata(strata)
			self.strata = strata
		end
		function f:SetText(t)
			self.text = t
		end
		function f:SetScript(name, fn)
			self.scripts[name] = fn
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
		function f:CreateFontString()
			local s = fakeRegion("FontString")
			self.fontString = s
			return s
		end
		return f
	end

	local function create(kind, _, parent, template)
		local f = fakeRegion(kind)
		f.parent, f.template = parent, template
		if template == "BackdropTemplate" then
			function f:SetBackdrop(backdrop)
				self.backdrop = backdrop
			end
		end
		frames[#frames + 1] = f
		templates[#templates + 1] = template or "none"
		return f
	end

	local function byTemplate(template)
		for _, f in ipairs(frames) do
			if f.template == template then
				return f
			end
		end
	end

	local function prompt()
		return frames[1]
	end

	local function newVerify(opts)
		opts = opts or {}
		opts.printLine = function(t)
			printed[#printed + 1] = t
		end
		opts.printHeader = function() end
		local v = lib:NewVerify(store, opts)
		v:Step({ name = "Basics", tags = { "core" }, run = function() end })
		v:Step({ name = "Money", tags = { "money" }, run = function() end })
		return v
	end

	local function printedLine(line)
		for _, t in ipairs(printed) do
			if t == line then
				return true
			end
		end
		return false
	end

	before_each(function()
		lib = assert(loadfile("LibGameTest-1.0/LibGameTest-1.0.lua"))()
		frames, templates, reloads, popups, printed, timers = {}, {}, 0, 0, {}, {}
		_G.UIParent = {}
		_G.CreateFrame = create
		_G.BackdropTemplateMixin = {}
		_G.ReloadUI = function()
			reloads = reloads + 1
		end
		_G.StaticPopup_Show = function()
			popups = popups + 1
		end
		_G.C_Timer = {
			After = function(_, fn)
				timers[#timers + 1] = fn
			end,
		}
		local root = {}
		store = lib:NewResultsStore({
			root = function()
				return root
			end,
			printLine = function() end,
		})
		verify = newVerify()
	end)

	after_each(function()
		_G.UIParent, _G.CreateFrame, _G.BackdropTemplateMixin = nil, nil, nil
		_G.ReloadUI, _G.StaticPopup_Show, _G.C_Timer = nil, nil, nil
	end)

	it("builds nothing before a run ends", function()
		verify:Run("list")
		verify:Run("nope")
		assert.equals(0, #frames)
	end)

	it("shows the frame after a run, with how many steps ran", function()
		verify:Run()
		assert.is_true(prompt():IsShown())
		assert.equals("Verify finished: 1 of 2 steps. Click Reload to save results.", prompt().fontString.text)
		assert.equals("Reload", byTemplate("UIPanelButtonTemplate").text)
		assert.equals(0, reloads)
		assert.is_false(printedLine("Results save on the next /reload."))
	end)

	it("waits for an async step before showing", function()
		local ctxSeen
		verify:Step({
			name = "Slow",
			tags = { "core" },
			async = true,
			run = function(ctx)
				ctxSeen = ctx
			end,
		})
		verify:Run()
		assert.equals(0, #frames)
		ctxSeen:done()
		table.remove(timers)() -- the next frame
		assert.is_true(prompt():IsShown())
	end)

	it("shows after a run that picked no step", function()
		verify = newVerify({ defaultTags = { "none" } })
		verify:Run()
		assert.equals("Verify finished: 0 of 2 steps. Click Reload to save results.", prompt().fontString.text)
	end)

	it("the Reload button reloads the interface", function()
		verify:Run()
		byTemplate("UIPanelButtonTemplate").scripts.OnClick()
		assert.equals(1, reloads)
	end)

	it("the close button hides the frame without reloading", function()
		verify:Run()
		byTemplate("UIPanelCloseButton").scripts.OnClick()
		assert.is_false(prompt():IsShown())
		assert.equals(0, reloads)
	end)

	it("noreload shows no frame and says when results save", function()
		verify:Run("noreload")
		assert.equals(0, #frames)
		assert.is_true(printedLine("Results save on the next /reload."))
	end)

	it("noreload leaves an earlier prompt hidden", function()
		verify:Run()
		verify:Run("noreload")
		assert.is_false(prompt():IsShown())
	end)

	it("reuses one frame, across verifies too, with the latest count", function()
		verify:Run()
		verify:Run("all")
		newVerify({ suite = "Other" }):Run("money")
		assert.equals(3, #frames)
		assert.is_true(prompt():IsShown())
		assert.equals("Verify finished: 1 of 2 steps. Click Reload to save results.", prompt().fontString.text)
	end)

	it("is hidden while the same verify runs again", function()
		local ctxSeen
		verify:Step({
			name = "Slow",
			tags = { "slow" },
			async = true,
			run = function(ctx)
				ctxSeen = ctx
			end,
		})
		verify:Run()
		verify:Run("slow")
		assert.is_false(prompt():IsShown())
		ctxSeen:done()
		table.remove(timers)()
		assert.is_true(prompt():IsShown())
	end)

	it("is hidden while another verify runs", function()
		verify:Run()
		local other = newVerify({ suite = "Other" })
		local ctxSeen
		other:Step({
			name = "Slow",
			tags = { "slow" },
			async = true,
			run = function(ctx)
				ctxSeen = ctx
			end,
		})
		other:Run("slow")
		assert.is_false(prompt():IsShown())
		ctxSeen:done()
		table.remove(timers)()
		assert.is_true(prompt():IsShown())
	end)

	it("stays up when no run starts", function()
		verify:Run()
		verify:Run("list")
		verify:Run("nope")
		assert.is_true(prompt():IsShown())
	end)

	it("sits in a strata above the results window's default", function()
		verify:Run()
		assert.equals("FULLSCREEN_DIALOG", prompt().strata)
	end)

	it("takes the mouse, so clicks do not pass through", function()
		verify:Run()
		assert.is_true(prompt().mouse)
	end)

	it("uses the backdrop template when the client has it", function()
		verify:Run()
		assert.equals("BackdropTemplate", prompt().template)
		assert.is_table(prompt().backdrop)
	end)

	it("asks for no template on a client without it", function()
		_G.BackdropTemplateMixin = nil
		verify:Run()
		assert.equals("none", templates[1])
		assert.is_true(prompt():IsShown())
	end)

	it("takes createFrame from the options", function()
		_G.CreateFrame = nil
		verify = newVerify({ createFrame = create })
		verify:Run()
		assert.is_true(prompt():IsShown())
	end)

	it("never shows a StaticPopup", function()
		verify:Run()
		byTemplate("UIPanelCloseButton").scripts.OnClick()
		verify:Run()
		byTemplate("UIPanelButtonTemplate").scripts.OnClick()
		verify:Run("noreload")
		assert.equals(0, popups)
	end)
end)
