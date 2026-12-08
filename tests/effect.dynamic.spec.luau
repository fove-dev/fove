--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local signal = Fove.signal
local effect = Fove.effect

test.case("effect tracks dynamic dependencies", function(asserts)
	
	local enabled, setEnabled = signal(true)
	local a, setA = signal(1)
	local b, setB = signal(2)

	local runs = 0
	local value = 0

	effect(function()
		
		runs += 1

		if enabled() then
			value = a()
		else
			value = b()
		end
	end)

	asserts.eq(value, 1)
	asserts.eq(runs, 1)

	setA(10)

	asserts.eq(value, 10)
	asserts.eq(runs, 2)

	setEnabled(false)

	asserts.eq(value, 2)
	asserts.eq(runs, 3)

	setA(20)

	asserts.eq(value, 2)
	asserts.eq(runs, 3)

	setB(30)

	asserts.eq(value, 30)
	asserts.eq(runs, 4)
end)

test.case("effect can resubscribe to previous dependencies", function(asserts)
	
	local enabled, setEnabled = signal(true)
	local a, setA = signal(1)
	local b, setB = signal(2)

	local runs = 0

	effect(function()

		runs += 1

		if enabled() then
			a()
		else
			b()
		end
	end)

	asserts.eq(runs, 1)

	setEnabled(false)
	asserts.eq(runs, 2)

	setA(10)
	asserts.eq(runs, 2)

	setEnabled(true)
	asserts.eq(runs, 3)

	setA(20)
	asserts.eq(runs, 4)

	setB(30)
	asserts.eq(runs, 4)
end)

test.case("failed effect reruns remove partial dependencies", function(asserts)
	
	local trigger, setTrigger = signal(false)
	local value, setValue = signal(0)

	local runs = 0

	effect(function()
		
		runs += 1

		if not trigger() then return end

		value()
		error("oops")
	end)

	asserts.eq(runs, 1)

	pcall(function() setTrigger(true) end)

	asserts.eq(runs, 2)

	setValue(10)

	asserts.eq(runs, 2)
end)