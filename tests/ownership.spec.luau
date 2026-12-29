--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)
local Ownership = require(`../src/core/internal/ownership`)

local signal = Fove.signal
local effect = Fove.effect

test.case("owners dispose owned effects", function(asserts)

	local owner = Ownership.create()

	local value, setValue = signal(0)
	local runs = 0

	Ownership.run(owner, function()

		effect(function() value(); runs += 1 end)
	end)

	asserts.eq(runs, 1)

	setValue(1)
	asserts.eq(runs, 2)

	Ownership.dispose(owner)

	setValue(2)
	asserts.eq(runs, 2)
end)

test.case("resources created by a cleanup end with it", function(asserts)

	local source, setSource = signal(0)
	local value, setValue = signal(0)
	local events: { string } = {}
	local runs = 0

	local stop = effect(function()
		source()

		Fove.onCleanup(function()
			effect(function() value(); runs += 1 end)

			Fove.onCleanup(function() table.insert(events, "nested") end)

			table.insert(events, "cleanup")
		end)
	end)

	setSource(1)
	setValue(1)

	asserts.eq(table.concat(events, ","), "cleanup,nested")
	asserts.eq(runs, 1)

	stop()
	setValue(2)

	asserts.eq(table.concat(events, ","), "cleanup,nested,cleanup,nested")
	asserts.eq(runs, 2)
end)

test.case("an effect created by a cleanup never reacts to the next cleanup", function(asserts)

	local owner = Ownership.create()
	local value, setValue = signal(0)
	local runs = 0

	Ownership.run(owner, function()

		Fove.onCleanup(function() setValue(1) end)
		Fove.onCleanup(function() effect(function() value(); runs += 1 end) end)
	end)

	Ownership.dispose(owner)

	asserts.eq(value(), 1)
	asserts.eq(runs, 1)
end)

test.case("a cleanup never joins the owner that disposes it", function(asserts)

	local owner = Ownership.create()
	local trigger, setTrigger = signal(false)
	local cleanups = 0

	Ownership.run(owner, function()
		Fove.onCleanup(function()

			Fove.onCleanup(function() cleanups += 1 end)
		end)
	end)

	local stop = effect(function()
		if trigger() then Ownership.dispose(owner) end
	end)

	setTrigger(true)
	asserts.eq(cleanups, 1)

	stop()
	asserts.eq(cleanups, 1)
end)

test.case("the first cleanup error is reported, even from a nested cleanup", function(asserts)

	for _,outerFails in { false, true } do

		local owner = Ownership.create()

		Ownership.run(owner, function()

			Fove.onCleanup(function() error("next failed", 0) end)

			Fove.onCleanup(function()
				Fove.onCleanup(function() error("nested failed", 0) end)

				if outerFails then error("outer failed", 0) end
			end)
		end)

		local success, err = pcall(Ownership.dispose, owner)

		asserts.eq(success, false)
		asserts.eq(err, if outerFails then "outer failed" else "nested failed")
	end
end)