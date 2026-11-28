local lib

describe("Runner", function()
	local lines, headers, raised

	local function newRunner(extra)
		local opts = {
			printHeader = function(m)
				headers[#headers + 1] = m
			end,
			printLine = function(m)
				lines[#lines + 1] = m
			end,
			raiseError = function(m)
				raised = m
			end,
		}
		for k, v in pairs(extra or {}) do
			opts[k] = v
		end
		return lib:NewRunner("Suite", opts)
	end

	before_each(function()
		lib = assert(loadfile("LibGameTest-1.0/LibGameTest-1.0.lua"))()
		lines, headers, raised = {}, {}, nil
	end)

	it("counts passes and failures", function()
		local r = newRunner()
		r:assertEqual(1, 1, "a")
		r:assertEqual(1, 2, "b")
		assert.equals(1, r.successCount)
		assert.equals(1, r.failureCount)
	end)

	it("runTestSafely records an error as a failure with its message", function()
		local r = newRunner()
		r:runTestSafely(function()
			error("boom")
		end, "throws")
		assert.equals(1, r.failureCount)
		assert.matches("boom", r.tests["throws"].err)
	end)

	it("runTestSafely passes arguments through", function()
		local r = newRunner()
		local seen
		r:runTestSafely(function(a, b)
			seen = a + b
		end, "args", 2, 3)
		assert.equals(5, seen)
		assert.equals(1, r.successCount)
	end)

	it("prints the header, the dots and the success count", function()
		local r = newRunner()
		r:assertEqual(1, 1, "a")
		r:displayResults()
		assert.same({ "Suite" }, headers)
		assert.matches("Successes: 1", lines[#lines])
		assert.is_nil(raised)
	end)

	it("flushes each section's dots under its own label", function()
		local r = newRunner()
		r:section("First")
		r:assertEqual(1, 1, "a")
		r:section("Second")
		r:assertEqual(1, 1, "b")
		r:displayResults()
		assert.matches("^First:", lines[1])
		assert.matches("^Second:", lines[2])
	end)

	it("raises an error listing every failure, sorted", function()
		local r = newRunner()
		r:assertEqual(1, 2, "zeta")
		r:assertEqual("x", "y", "alpha", "why")
		r:displayResults()
		assert.matches("Failures: 2", table.concat(lines, "\n"))
		local alpha = raised:find("alpha: expected y, got x %(why%)")
		local zeta = raised:find("zeta: expected 2, got 1")
		assert.is_truthy(alpha)
		assert.is_truthy(zeta)
		assert.is_true(alpha < zeta)
	end)

	it("hands the outcome to the recorder before raising", function()
		local recorded
		local order = {}
		local r = newRunner({
			record = function(result)
				recorded = result
				order[#order + 1] = "record"
			end,
			raiseError = function()
				order[#order + 1] = "raise"
			end,
		})
		r:assertEqual(1, 1, "ok")
		r:assertEqual(1, 2, "bad")
		r:displayResults()
		assert.same({ "record", "raise" }, order)
		assert.equals("Suite", recorded.suite)
		assert.equals(1, recorded.successes)
		assert.equals(1, recorded.failures)
		assert.same({ "bad: expected 2, got 1" }, recorded.failed)
	end)

	it("does not need a recorder", function()
		local r = newRunner()
		r:assertEqual(1, 1, "ok")
		assert.has_no.errors(function()
			r:displayResults()
		end)
	end)

	it("reset clears the counts and the sections", function()
		local r = newRunner()
		r:section("S")
		r:assertEqual(1, 2, "bad")
		r:reset()
		assert.equals(0, r.failureCount)
		assert.is_nil(r.currentSection)
		assert.same({}, r.tests)
	end)
end)
