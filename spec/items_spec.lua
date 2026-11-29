local lib

describe("WhenItemsLoaded", function()
	local timers, loadCallbacks, created

	local function fireTimers(upTo)
		table.sort(timers, function(a, b)
			return a.delay < b.delay
		end)
		for _, t in ipairs(timers) do
			if not t.fired and (upTo == nil or t.delay <= upTo) then
				t.fired = true
				t.fn()
			end
		end
	end

	local function item(kind, ref)
		created[#created + 1] = { kind = kind, ref = ref }
		return {
			ContinueOnItemLoad = function(_, cb)
				loadCallbacks[#loadCallbacks + 1] = cb
			end,
		}
	end

	before_each(function()
		lib = assert(loadfile("LibGameTest-1.0/LibGameTest-1.0.lua"))()
		timers, loadCallbacks, created = {}, {}, {}
		_G.C_Timer = {
			After = function(delay, fn)
				timers[#timers + 1] = { delay = delay, fn = fn }
			end,
		}
		_G.Item = {
			CreateFromItemID = function(_, id)
				return item("id", id)
			end,
			CreateFromItemLink = function(_, link)
				return item("link", link)
			end,
		}
	end)

	after_each(function()
		_G.C_Timer, _G.Item = nil, nil
	end)

	it("creates items from ids and links", function()
		lib:WhenItemsLoaded({ 25, "item:36" }, function() end)
		assert.same({ { kind = "id", ref = 25 }, { kind = "link", ref = "item:36" } }, created)
	end)

	it("calls back after every item loaded and the settle pause", function()
		local got
		lib:WhenItemsLoaded({ 1, 2 }, function(loaded, total)
			got = { loaded, total }
		end, { settle = 1, timeout = 10 })
		loadCallbacks[1]()
		assert.is_nil(got)
		loadCallbacks[2]()
		assert.is_nil(got) -- waiting out the settle pause
		fireTimers(1)
		assert.same({ 2, 2 }, got)
	end)

	it("calls back once when the timeout fires with items still missing", function()
		local calls = {}
		lib:WhenItemsLoaded({ 1, 2, 3 }, function(loaded, total)
			calls[#calls + 1] = { loaded, total }
		end, { settle = 0, timeout = 5 })
		loadCallbacks[1]()
		fireTimers() -- the timeout, then the settle
		assert.same({ { 1, 3 } }, calls)
	end)

	it("does not call back twice when everything loaded before the timeout", function()
		local calls = 0
		lib:WhenItemsLoaded({ 1 }, function()
			calls = calls + 1
		end, { settle = 0, timeout = 5 })
		loadCallbacks[1]()
		fireTimers()
		assert.equals(1, calls)
	end)

	it("an empty list calls back after the settle pause", function()
		local got
		lib:WhenItemsLoaded({}, function(loaded, total)
			got = { loaded, total }
		end, { settle = 0 })
		fireTimers()
		assert.same({ 0, 0 }, got)
	end)

	it("a client without the Item mixin calls back with nothing loaded", function()
		_G.Item = nil
		local got
		lib:WhenItemsLoaded({ 1, 2 }, function(loaded, total)
			got = { loaded, total }
		end, { settle = 0 })
		fireTimers()
		assert.same({ 0, 2 }, got)
	end)
end)
