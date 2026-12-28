--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local signal = Fove.signal
local effect = Fove.effect
local mount = Fove.mount
local show = Fove.show

test.case("show creates its component while the condition is true", function(asserts)

	local visible, setVisible = signal(false)
	local created = 0
	local cleanups = 0

	local function component()
		created += 1

		Fove.onCleanup(function() cleanups += 1 end)
	end

	local root = mount(nil:: any, function() return show(visible, component) end)

	asserts.eq(created, 0)

	setVisible(true)

	asserts.eq(created, 1)
	asserts.eq(cleanups, 0)

	setVisible(false)

	asserts.eq(created, 1)
	asserts.eq(cleanups, 1)

	root:destroy()

	asserts.eq(cleanups, 1)
end)

test.case("show alternates between its component and its fallback", function(asserts)

	local visible, setVisible = signal(true)
	local events: { string } = {}

	local function create(name: string): () -> ()
		return function()
			table.insert(events, `+{name}`)

			Fove.onCleanup(function() table.insert(events, `-{name}`) end)
		end
	end

	local root = mount(nil:: any, function() return show(visible, create("shop"), create("closed")) end)

	setVisible(false)
	setVisible(true)
	root:destroy()

	asserts.eq(table.concat(events, " "), "+shop -shop +closed -closed +shop -shop")
end)

test.case("show keeps its component when the condition remains truthy", function(asserts)

	local count, setCount = signal(1:: number?)
	local created = 0

	local root = mount(nil:: any, function() return show(count, function() created += 1 end) end)

	setCount(2)
	asserts.eq(created, 1)

	setCount(nil)
	setCount(3)
	asserts.eq(created, 2)

	root:destroy()
end)

test.case("reads in a shown component do not create it again", function(asserts)

	local name, setName = signal("First")
	local created = 0

	local root = mount(nil:: any, function()

		return show(function() return true end, function() name(); created += 1 end)
	end)

	setName("Second")

	asserts.eq(created, 1)

	root:destroy()
end)

test.case("hidden components never observe the value that hid them", function(asserts)

	local user, setUser = signal({ name = "Fove" }:: { name: string }?)
	local names = {}

	local function component()

		effect(function() table.insert(names, (user():: { name: string }).name) end)
	end

	local root = mount(nil:: any, function() return show(user, component) end)

	setUser({ name = "Lute" })
	setUser(nil)

	asserts.eq(table.concat(names, ","), "Fove,Lute")

	root:destroy()
end)

test.case("destroying a root disposes shown components and stops their conditions", function(asserts)

	local visible, setVisible = signal(true)
	local value, setValue = signal(0)
	local created = 0
	local runs = 0

	local function component()
		created += 1

		effect(function() value(); runs += 1 end)
	end

	local root = mount(nil:: any, function() return show(visible, component) end)

	root:destroy()

	setValue(1)
	setVisible(false)
	setVisible(true)

	asserts.eq(created, 1)
	asserts.eq(runs, 1)
end)

test.case("shown components can contain another show", function(asserts)

	local outer, setOuter = signal(true)
	local inner, setInner = signal(true)
	local created = 0
	local cleanups = 0

	local function component()
		created += 1

		Fove.onCleanup(function() cleanups += 1 end)
	end

	local root = mount(nil:: any, function()

		return show(outer, function() return show(inner, component) end)
	end)

	setInner(false)
	setInner(true)
	asserts.eq(created, 2)

	setOuter(false)
	asserts.eq(cleanups, 2)

	setInner(false)
	setInner(true)
	asserts.eq(created, 2)

	root:destroy()
end)

test.case("a shown component that fails disposes the mount and preserves the error", function(asserts)

	local cleanups = 0

	local success, err = pcall(mount, nil:: any, function()
		return show(function() return true end, function()
			Fove.onCleanup(function() cleanups += 1 end)

			error("component failed", 0)
		end)
	end)

	asserts.eq(success, false)
	asserts.eq(tostring(err), "component failed")
	asserts.eq(cleanups, 1)
end)

test.case("show rejects a condition that is not a function", function(asserts)

	local success, err = pcall(show:: any, true, function() end)

	asserts.eq(success, false)
	asserts.strContains(tostring(err), "show condition must be a function")
end)