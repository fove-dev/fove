--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)
local Ownership = require(`../src/core/internal/ownership`)

local signal = Fove.signal
local effect = Fove.effect
local mount = Fove.mount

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

test.case("an owned effect never reacts to the cleanups of its owner", function(asserts)

	local value, setValue = signal(0)
	local runs = 0

	local function component()
		effect(function() value(); runs += 1 end)

		Fove.onCleanup(function() setValue(value() + 1) end)
	end

	local stop = effect(component)
	stop()
	asserts.eq(runs, 1)

	local root = mount(nil:: any, component)
	root:destroy()
	asserts.eq(runs, 2)

	pcall(mount, nil:: any, function() component(); return error("component failed", 0) end)
	asserts.eq(runs, 3)

	asserts.eq(value(), 3)
end)

test.case("an outside effect reacts after every cleanup of a disposal", function(asserts)

	local open, setOpen = signal(true)
	local events: { string } = {}

	local stop = effect(function() if not open() then table.insert(events, "effect") end end)

	local root = mount(nil:: any, function()

		Fove.onCleanup(function() table.insert(events, "last cleanup") end)
		Fove.onCleanup(function()
			setOpen(false)

			table.insert(events, "first cleanup")
		end)
	end)

	root:destroy()
	asserts.eq(table.concat(events, ","), "first cleanup,last cleanup,effect")

	stop()
end)

test.case("a cleanup error is reported before the error of an effect it triggers", function(asserts)

	for _,cleanupFails in { true, false } do

		local open, setOpen = signal(true)
		local owner = Ownership.create()

		effect(function() if not open() then error("effect failed", 0) end end)

		Ownership.run(owner, function()

			Fove.onCleanup(function() if cleanupFails then error("cleanup failed", 0) end end)
			Fove.onCleanup(function() setOpen(false) end)
		end)

		local success, err = pcall(Ownership.dispose, owner)

		asserts.eq(success, false)
		asserts.eq(err, if cleanupFails then "cleanup failed" else "effect failed")
	end
end)