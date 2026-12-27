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