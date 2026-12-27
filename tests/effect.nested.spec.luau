--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local onCleanup = Fove.onCleanup
local signal = Fove.signal
local effect = Fove.effect
local batch = Fove.batch

test.case("nested effects are disposed before parent reruns", function(asserts)

	local outer, setOuter = signal(0)
	local inner, setInner = signal(0)

	local outerRuns = 0
	local innerRuns = 0

	effect(function()
		outer()

		outerRuns += 1

		effect(function() inner(); innerRuns += 1 end)
	end)

	asserts.eq(outerRuns, 1)
	asserts.eq(innerRuns, 1)

	setInner(1)

	asserts.eq(outerRuns, 1)
	asserts.eq(innerRuns, 2)

	setOuter(1)

	asserts.eq(outerRuns, 2)
	asserts.eq(innerRuns, 3)

	setInner(2)

	asserts.eq(outerRuns, 2)
	asserts.eq(innerRuns, 4)
end)

test.case("nested effects are removed when their branch disappears", function(asserts)

	local enabled, setEnabled = signal(true)
	local value, setValue = signal(0)

	local runs = 0

	effect(function()
		if not enabled() then return end

		effect(function() value(); runs += 1 end)
	end)

	asserts.eq(runs, 1)

	setValue(1)
	asserts.eq(runs, 2)

	setEnabled(false)

	setValue(2)

	asserts.eq(runs, 2)
end)

test.case("nested effect cleanup runs when parent reruns", function(asserts)

	local value, setValue = signal(0)

	local cleanups = 0

	effect(function()

		value()

		effect(function()

			onCleanup(function() cleanups += 1 end)
		end)
	end)

	asserts.eq(cleanups, 0)

	setValue(1)

	asserts.eq(cleanups, 1)
end)

test.case("parents run before nested effects queued earlier", function(asserts)

	local visible, setVisible = signal(true)
	local name, setName = signal("Fove":: string?)

	local lengths = {}

	effect(function()
		if not visible() then return end

		effect(function() table.insert(lengths, #(name():: string)) end)
	end)

	-- The nested effect is queued first, but its branch no longer exists
	batch(function()
		setName(nil)

		setVisible(false)
	end)

	asserts.eq(#lengths, 1)
	asserts.eq(lengths[1], 4)
end)

test.case("nested effects never observe values rejected by their parent", function(asserts)

	local value, setValue = signal(0)

	local staleRuns = 0

	effect(function()
		
		if value() ~= 0 then return end

		for _ = 1, 20 do

			effect(function() if value() ~= 0 then staleRuns += 1 end end)
		end
	end)

	setValue(1)

	asserts.eq(staleRuns, 0)
end)