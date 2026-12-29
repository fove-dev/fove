--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local computed = Fove.computed
local signal = Fove.signal

test.case("computed is lazy", function(asserts)

	local runs = 0

	local value = computed(function() runs += 1; return 10 end)

	asserts.eq(runs, 0)
	asserts.eq(value(), 10)
	asserts.eq(runs, 1)
end)

test.case("computed caches its value", function(asserts)

	local runs = 0

	local value = computed(function() runs += 1; return 10 end)

	value()
	value()
	value()

	asserts.eq(runs, 1)
end)

test.case("computed recomputes lazily after dependency changes", function(asserts)

	local value, setValue = signal(10)
	local runs = 0

	local doubled = computed(function() runs += 1; return value()*2 end)

	asserts.eq(doubled(), 20)
	asserts.eq(runs, 1)

	setValue(20)

	asserts.eq(runs, 1)
	asserts.eq(doubled(), 40)
	asserts.eq(runs, 2)
end)

test.case("computed values can depend on other computed values", function(asserts)

	local value, setValue = signal(2)

	local doubled = computed(function() return value()*2 end)
	local squared = computed(function() return doubled()^2 end)

	asserts.eq(squared(), 16)

	setValue(3)

	asserts.eq(squared(), 36)
end)

test.case("computed tracks dynamic dependencies", function(asserts)

	local enabled, setEnabled = signal(true)
	local a, setA = signal(1)
	local b, setB = signal(2)

	local runs = 0

	local selected = computed(function()
		runs += 1

		if enabled() then return a() end

		return b()
	end)

	asserts.eq(selected(), 1)
	asserts.eq(runs, 1)

	setEnabled(false)

	asserts.eq(selected(), 2)
	asserts.eq(runs, 2)

	setA(10)

	asserts.eq(selected(), 2)
	asserts.eq(runs, 2)

	setB(20)

	asserts.eq(selected(), 20)
	asserts.eq(runs, 3)
end)

test.case("computed supports optional values", function(asserts)

	local enabled, setEnabled = signal(false)

	local value = computed(function(): number?
		if enabled() then return 10 end

		return nil
	end)

	asserts.eq(value(), nil)

	setEnabled(true)

	asserts.eq(value(), 10)

	setEnabled(false)

	asserts.eq(value(), nil)
end)

test.case("computed keeps a nil result when its dependencies did not change", function(asserts)

	local count, setCount = signal(1)
	local runs = 0

	local positive = computed(function() return count() > 0 end)
	local value = computed(function()
		positive()

		runs += 1

		return nil
	end)

	asserts.eq(value(), nil)

	setCount(2)

	asserts.eq(value(), nil)
	asserts.eq(runs, 1)
end)

test.case("computed can retry after errors", function(asserts)

	local shouldFail, setShouldFail = signal(true)
	local runs = 0

	local value = computed(function()
		runs += 1

		if shouldFail() then error("oops") end

		return 10
	end)

	local success = pcall(value)

	asserts.eq(success, false)
	asserts.eq(runs, 1)

	setShouldFail(false)

	asserts.eq(value(), 10)
	asserts.eq(runs, 2)
end)

test.case("computed stays lazy across multiple invalidations", function(asserts)

	local a, setA = signal(1)
	local b, setB = signal(2)

	local runs = 0

	local total = computed(function() runs += 1; return a() + b() end)

	asserts.eq(total(), 3)
	asserts.eq(runs, 1)

	setA(10)
	setB(20)

	asserts.eq(runs, 1)
	asserts.eq(total(), 30)
	asserts.eq(runs, 2)
end)

test.case("computed detects direct circular dependencies", function(asserts)

	local recursive: (() -> number)? = nil

	recursive = computed(function() return assert(recursive, "computed is nil")() + 1 end)

	local value = assert(recursive, "computed is nil")
	local success, err = pcall(value)

	asserts.eq(success, false)
	asserts.eq(string.find(tostring(err), "circular computed dependency", 1, true) ~= nil, true)
end)

test.case("computed detects indirect circular dependencies", function(asserts)

	local a: (() -> number)? = nil
	local b: (() -> number)? = nil

	a = computed(function() return assert(b, "computed B is nil")() + 1 end)
	b = computed(function() return assert(a, "computed A is nil")() + 1 end)

	local value = assert(a, "computed A is nil")
	local success, err = pcall(value)

	asserts.eq(success, false)
	asserts.eq(string.find(tostring(err), "circular computed dependency", 1, true) ~= nil, true)
end)

test.case("computed recovers after circular dependency errors", function(asserts)

	local circular, setCircular = signal(true)
	local recursive: (() -> number)? = nil

	recursive = computed(function()
		if circular() then return assert(recursive, "computed is nil")() + 1 end

		return 42
	end)

	local value = assert(recursive, "computed is nil")

	local success = pcall(value)
	asserts.eq(success, false)

	setCircular(false)

	asserts.eq(value(), 42)
	asserts.eq(value(), 42)
end)

test.case("effects do not rerun when a computed keeps its value", function(asserts)

	local count, setCount = signal(1)
	local runs = 0

	local positive = computed(function() return count() > 0 end)

	Fove.effect(function() positive(); runs += 1 end)

	setCount(2)

	setCount(3)

	asserts.eq(runs, 1)

	setCount(-1)

	asserts.eq(runs, 2)
end)

test.case("effects are notified when a failed computed recovers", function(asserts)

	local ready, setReady = signal(false)
	local results = {}

	local value = computed(function()
		if not ready() then error("bad", 0) end

		return "good"
	end)

	Fove.effect(function()
		local _,result = pcall(value)

		table.insert(results, result)
	end)

	setReady(true)

	asserts.eq(#results, 2)
	asserts.eq(results[1], "bad")
	asserts.eq(results[2], "good")
end)

test.case("effects are notified when a failed computed recovers with nil", function(asserts)

	local ready, setReady = signal(false)
	local results = {}

	local value = computed(function()
		if not ready() then error("bad", 0) end

		return nil
	end)

	Fove.effect(function()
		local success = pcall(value)

		table.insert(results, success)
	end)

	setReady(true)

	asserts.eq(#results, 2)
	asserts.eq(results[1], false)
	asserts.eq(results[2], true)
end)

test.case("failed computed without dependencies retries on the next read", function(asserts)

	local ready = false

	local value = computed(function()
		if not ready then error("bad", 0) end

		return "good"
	end)

	local success, err = pcall(value)

	asserts.eq(success, false)
	asserts.eq(err, "bad")

	ready = true

	asserts.eq(value(), "good")
end)

test.case("failed computed keeps failing when its dependencies did not change", function(asserts)

	local count, setCount = signal(1)

	local positive = computed(function() return count() > 0 end)
	local value = computed(function()
		if positive() then error("bad", 0) end

		return "good"
	end)

	local success = pcall(value)
	asserts.eq(success, false)

	setCount(2)

	local successAgain, err = pcall(value)

	asserts.eq(successAgain, false)
	asserts.eq(err, "bad")
end)

test.case("computed cleanup runs before it recalculates and not when a reader reruns", function(asserts)

	local count, setCount = signal(1)
	local trigger, setTrigger = signal(0)
	local cleanups = 0

	local value = computed(function()
		Fove.onCleanup(function() cleanups += 1 end)

		return count()
	end)

	Fove.effect(function() trigger(); value() end)

	setTrigger(1)
	asserts.eq(cleanups, 0)

	setCount(2)
	asserts.eq(cleanups, 1)
end)

test.case("computed detects and recovers from cycles that appear after an update", function(asserts)

	for length = 2, 5 do

		local circular, setCircular = signal(false)
		local values: { () -> number } = {}
		local runs = 0

		values[1] = computed(function()
			runs += 1

			if circular() then return values[length]() end

			return 1
		end)

		for index = 2, length do

			values[index] = computed(function() return values[index - 1]() + 1 end)
		end

		asserts.eq(values[length](), length)

		runs = 0
		setCircular(true)

		for index = 1, length do

			local success, err = pcall(values[index])

			asserts.eq(success, false)
			asserts.strContains(tostring(err), "circular computed dependency")
		end

		asserts.eq(runs, 1)

		setCircular(false)

		asserts.eq(values[1](), 1)
		asserts.eq(values[length](), length)
	end
end)

test.case("effects are notified when a cycle appears and disappears", function(asserts)

	local circular, setCircular = signal(false)
	local last: (() -> number)? = nil
	local results = {}

	local first = computed(function()
		if circular() then return (last:: () -> number)() end

		return 1
	end)

	local middle = computed(function() return first() + 1 end)

	last = computed(function() return middle() + 1 end)

	Fove.effect(function()
		local success, result = pcall(last:: () -> number)

		table.insert(results, if success then tostring(result) else "failed")
	end)

	setCircular(true)
	setCircular(false)

	asserts.eq(#results, 3)
	asserts.eq(results[1], "3")
	asserts.eq(results[2], "failed")
	asserts.eq(results[3], "3")
end)

test.case("computed cleanup errors reach the caller through effects", function(asserts)

	local value, setValue = signal(0)

	local derived = computed(function()
		Fove.onCleanup(function() error("cleanup failed", 0) end)

		return value()
	end)

	Fove.effect(function() derived() end)

	local success, err = pcall(setValue, 1)

	asserts.eq(success, false)
	asserts.eq(err, "cleanup failed")
end)

test.case("failed computed keeps its error until a dependency changes", function(asserts)

	local value, setValue = signal(0)
	local runs = 0
	local failures = 0

	local derived = computed(function()
		runs += 1

		if value() == 1 then error("bad", 0) end

		return value()
	end)

	for _=1, 3 do

		Fove.effect(function()
			local success, err = pcall(derived)
			if success then return end

			asserts.eq(err, "bad")
			failures += 1
		end)
	end

	runs = 0
	setValue(1)

	asserts.eq(runs, 1)
	asserts.eq(failures, 3)

	setValue(2)

	asserts.eq(derived(), 2)
	asserts.eq(runs, 2)
end)

test.case("an update reports a computed that fails before reading its dependencies", function(asserts)

	for _,readsOther in { false, true } do

		local value, setValue = signal(1)
		local other, setOther = signal(1)
		local runs = 0

		local derived = computed(function()
			runs += 1
			if runs == 2 then error("bad", 0) end

			return value()
		end)

		Fove.effect(function()
			if readsOther then other() end

			derived()
		end)

		local success, err = pcall(Fove.batch, function()
			setValue(2)
			setOther(2)
		end)

		asserts.eq(success, false)
		asserts.eq(err, "bad")
		asserts.eq(runs, 2)
	end
end)

test.case("readers recover from a computed that failed before reading its dependencies", function(asserts)

	local value, setValue = signal(1)
	local failing = false
	local runs = 0

	local derived = computed(function()
		runs += 1

		if failing then
			failing = false
			error("bad", 0)
		end

		return value()
	end)

	local results = { {}, {} }

	for _,reads in results do

		Fove.effect(function()
			local _,result = pcall(derived)

			table.insert(reads, tostring(result))
		end)
	end

	failing = true
	setValue(2)
	setValue(3)

	for _,reads in results do asserts.eq(table.concat(reads, ","), "1,bad,3") end

	asserts.eq(runs, 3)
end)

test.case("readers agree on a computed that failed before reading its dependencies", function(asserts)

	local value, setValue = signal(1)
	local runs = 0

	local derived = computed(function()
		runs += 1
		if runs == 2 then error("bad", 0) end

		return math.min(value(), 2)
	end)

	local fallback = computed(function()
		local success, result = pcall(derived)

		return if success then result else -1
	end)

	Fove.effect(function() fallback() end)

	setValue(2)

	asserts.eq(pcall(derived), false)
	asserts.eq(fallback(), -1)

	setValue(3)

	asserts.eq(derived(), 2)
	asserts.eq(fallback(), 2)
	asserts.eq(runs, 3)
end)

test.case("a read outside an update reports a dependency that failed before reading anything", function(asserts)

	for _,changesOther in { false, true } do

		local value, setValue = signal(1)
		local other, setOther = signal(1)
		local runs = 0

		local derived = computed(function()
			runs += 1
			if runs == 2 then error("bad", 0) end

			return value()
		end)

		local reader = computed(function() return other() + derived() end)

		asserts.eq(reader(), 2)

		setValue(2)
		if changesOther then setOther(2) end

		local success, err = pcall(reader)

		asserts.eq(success, false)
		asserts.eq(err, "bad")
		asserts.eq(runs, 2)
	end
end)

test.case("an early failure only recovers through dependencies that outlive the failed run", function(asserts)

	for _,createsInside in { false, true } do

		local value, setValue = signal(1)
		local runs = 0

		local function createChild(): () -> number

			return computed(function() return value() end)
		end

		local outside = createChild()

		local derived = computed(function()
			runs += 1
			if runs == 2 then error("bad", 0) end

			local child = if createsInside then createChild() else outside

			return child()
		end)

		asserts.eq(derived(), 1)

		setValue(2)
		asserts.eq(pcall(derived), false)

		setValue(3)
		asserts.eq(pcall(derived), not createsInside)
	end
end)

test.case("an update reports a cleanup left by a run that failed before reading its dependencies", function(asserts)

	local value, setValue = signal(1)
	local runs = 0

	local derived = computed(function()
		runs += 1

		if runs == 2 then
			Fove.onCleanup(function() error("cleanup failed", 0) end)
			error("bad", 0)
		end

		return value()
	end)

	local result = ""

	Fove.effect(function()
		local _,read = pcall(derived)
		result = tostring(read)
	end)

	setValue(2)
	asserts.eq(result, "bad")

	setValue(3)
	asserts.eq(result, "cleanup failed")
	asserts.eq(runs, 2)
end)

test.case("a failed computed that never had dependencies retries on every read of an update", function(asserts)

	local trigger, setTrigger = signal(1)
	local runs = 0

	local derived = computed(function(): number
		runs += 1

		error("bad", 0)
	end)

	Fove.effect(function()
		trigger()

		for _=1, 2 do pcall(derived) end
	end)

	runs = 0
	setTrigger(2)

	asserts.eq(runs, 2)
end)

test.case("effects see signals written by a computed during the dependency check", function(asserts)

	local source, setSource = signal(0)
	local trigger, setTrigger = signal(0)
	local results = {}

	local copy = computed(function() return source() end)
	local writer = computed(function() setSource(trigger()); return 0 end)

	Fove.effect(function()
		local value = copy()

		writer()
		table.insert(results, value)
	end)

	setTrigger(5)
	asserts.eq(results[#results], 5)

	setSource(9)
	asserts.eq(results[#results], 9)
end)