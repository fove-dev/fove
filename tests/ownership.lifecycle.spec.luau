--!strict

local test = require(`@std/test`)

local Fove = require(`../src`)
local Ownership = require(`../src/core/internal/ownership`)

local signal = Fove.signal
local computed = Fove.computed

test.case("ownership disposes callbacks in reverse order", function(asserts)

	local owner = Ownership.create()
	local order = {}

	Ownership.run(owner, function()

		Ownership.register(function() table.insert(order, "first") end)
		Ownership.register(function() table.insert(order, "second") end)
		Ownership.register(function() table.insert(order, "third") end)
	end)

	Ownership.dispose(owner)

	asserts.eq(order[1], "third")
	asserts.eq(order[2], "second")
	asserts.eq(order[3], "first")
end)

test.case("ownership dispose remains idempotent", function(asserts)

	local owner = Ownership.create()
	local runs = 0

	Ownership.run(owner, function()

		Ownership.register(function() runs += 1 end)
	end)

	Ownership.dispose(owner)
	Ownership.dispose(owner)

	asserts.eq(runs, 1)
end)

test.case("owned computed values cannot be reused after disposal", function(asserts)

	local owner = Ownership.create()
	local source, setSource = signal(1)

	local runs = 0
	local derived: (() -> number)? = nil

	Ownership.run(owner, function()
		derived = computed(function() runs += 1; return source()*2 end)

		asserts.eq((derived:: () -> number)(), 2)
	end)

	asserts.eq(runs, 1)

	Ownership.dispose(owner)

	setSource(2)

	local success = pcall(function() (derived:: () -> number)() end)

	asserts.eq(success, false)
	asserts.eq(runs, 1)
end)

test.case("ownership completes cleanup after errors", function(asserts)

	local owner = Ownership.create()
	local order = {}

	Ownership.run(owner, function()

		Ownership.register(function() table.insert(order, "first") end)
		Ownership.register(function() table.insert(order, "failing"); error("cleanup failed") end)
		Ownership.register(function() table.insert(order, "last") end)
	end)

	local success = pcall(function() Ownership.dispose(owner) end)

	asserts.eq(success, false)

	asserts.eq(#order, 3)
	asserts.eq(order[1], "last")
	asserts.eq(order[2], "failing")
	asserts.eq(order[3], "first")

	local successAgain = pcall(function() Ownership.dispose(owner) end)

	asserts.eq(successAgain, true)
	asserts.eq(#order, 3)
end)

test.case("registering cleanup on a disposed owner does not track dependencies", function(asserts)

	local owner = Ownership.create()
	local value, setValue = signal(0)
	local runs = 0
	local cleanups = 0

	Ownership.dispose(owner)

	local stop = Fove.effect(function()

		runs += 1

		Ownership.run(owner, function()

			Ownership.register(function() value(); cleanups += 1 end)
		end)
	end)

	asserts.eq(runs, 1)
	asserts.eq(cleanups, 1)

	setValue(1)

	asserts.eq(runs, 1)
	asserts.eq(cleanups, 1)

	stop()
end)

test.case("computed disposed while checking its dependencies cannot be reused", function(asserts)

	local owner = Ownership.create()
	local trigger, setTrigger = signal(0)
	local value: (() -> number)? = nil

	local dependency = computed(function()
		if trigger() == 1 then Ownership.dispose(owner) end

		return 0
	end)

	Ownership.run(owner, function() value = computed(function() return dependency() end) end)

	local read = assert(value, "computed is nil")
	asserts.eq(read(), 0)

	setTrigger(1)
	pcall(read)

	local success, err = pcall(read)

	asserts.eq(success, false)
	asserts.strContains(tostring(err), "disposed computed")
end)