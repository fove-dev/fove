--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local signal = Fove.signal
local effect = Fove.effect
local batch = Fove.batch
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

test.case("show gives its component a getter that follows the value", function(asserts)

	local user, setUser = signal({ name = "Fove" }:: { name: string }?)
	local names = {}
	local created = 0
	local conditionRuns = 0
	local fallbackArguments = -1

	local function condition()
		conditionRuns += 1

		return user()
	end

	local function component(item: () -> { name: string })
		created += 1

		effect(function() table.insert(names, item().name) end)
	end

	local function fallback(...: unknown)

		fallbackArguments = select("#", ...)
	end

	local root = mount(nil:: any, function() return show(condition, component, fallback) end)

	setUser { name = "Lute" }
	setUser { name = "Rojo" }

	asserts.eq(table.concat(names, ","), "Fove,Lute,Rojo")
	asserts.eq(created, 1)
	asserts.eq(conditionRuns, 3)

	setUser(nil)

	asserts.eq(#names, 3)
	asserts.eq(fallbackArguments, 0)

	root:destroy()
end)

test.case("only nil and false hide the component", function(asserts)

	local value, setValue = signal(0:: any)
	local created = 0
	local item: () -> any

	local root = mount(nil:: any, function()

		return show(value, function(getItem) created += 1; item = getItem end)
	end)

	asserts.eq(item(), 0)

	setValue("")

	asserts.eq(item(), "")
	asserts.eq(created, 1)

	setValue(false)
	setValue(nil)
	setValue(1)

	asserts.eq(item(), 1)
	asserts.eq(created, 2)

	root:destroy()
end)

test.case("effects in a shown component run once for each new value", function(asserts)

	local count, setCount = signal(1)
	local reads = {}

	local function component(item: () -> number)

		effect(function() table.insert(reads, `{count()}:{item()}`) end)
	end

	local root = mount(nil:: any, function() return show(count, component) end)

	setCount(2)

	asserts.eq(table.concat(reads, ","), "1:1,2:2")

	root:destroy()
end)

test.case("a component cleanup reads the last value its show observed", function(asserts)

	local selected, setSelected = signal("Sword":: string?)
	local removed = {}

	local function component(item: () -> string)

		Fove.onCleanup(function() table.insert(removed, item()) end)
	end

	local root = mount(nil:: any, function() return show(selected, component) end)

	setSelected("Potion")

	batch(function()
		setSelected("Shield")
		setSelected(nil)
	end)

	asserts.eq(table.concat(removed, ","), "Potion")

	setSelected("Bow")
	root:destroy()

	asserts.eq(table.concat(removed, ","), "Potion,Bow")
end)

test.case("a component cleanup that changes the condition does not update its getter", function(asserts)

	local function destroyAndSet(newValue: any): string
		local selected, setSelected = signal("Potion":: any)
		local reads = {}

		local function component(item: () -> string)
			effect(function() table.insert(reads, tostring(item())) end)

			Fove.onCleanup(function()

				setSelected(newValue)
				table.insert(reads, `cleanup {item()}`)
			end)
		end

		local root = mount(nil:: any, function() return show(selected, component) end)

		root:destroy()

		return table.concat(reads, ",")
	end

	asserts.eq(destroyAndSet(nil), "Potion,cleanup Potion")
	asserts.eq(destroyAndSet(false), "Potion,cleanup Potion")
	asserts.eq(destroyAndSet("Shield"), "Potion,cleanup Potion")
end)

test.case("a getter from a removed component keeps its last value after a new mount", function(asserts)

	local selected, setSelected = signal("Sword":: string?)
	local callbacks: { () -> string } = {}

	local function component(item: () -> string)

		table.insert(callbacks, function() return item() end)
	end

	local root = mount(nil:: any, function() return show(selected, component) end)

	setSelected("Potion")
	setSelected(nil)
	asserts.eq(callbacks[1](), "Potion")

	setSelected("Shield")
	asserts.eq(callbacks[1](), "Potion")
	asserts.eq(callbacks[2](), "Shield")

	root:destroy()
	setSelected("Bow")

	asserts.eq(callbacks[1](), "Potion")
	asserts.eq(callbacks[2](), "Shield")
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

	setUser { name = "Lute" }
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

test.case("an update that fails disposes everything the show created and keeps the rest of the root", function(asserts)

	local scenarios = {
		{ failure = "condition", from = true },
		{ failure = "component", from = false },
		{ failure = "fallback", from = true },
		{ failure = "condition cleanup", from = true },
		{ failure = "component cleanup", from = true },
		{ failure = "fallback cleanup", from = false },
	}

	for _,scenario in scenarios do

		local visible, setVisible = signal(scenario.from)
		local value, setValue = signal(0)
		local failing = false
		local alive = 0
		local conditionRuns = 0
		local siblingRuns = 0

		local function failAt(source: string)

			if failing and source == scenario.failure then error(`{source} failed`, 0) end
		end

		local function createResource(name: string)
			failAt(name)
			alive += 1

			Fove.onCleanup(function()
				alive -= 1

				failAt(`{name} cleanup`)
			end)
		end

		local function condition(): boolean
			effect(function() value(); conditionRuns += 1 end)

			createResource("condition")

			return visible()
		end

		local root = mount(nil:: any, function()
			effect(function() value(); siblingRuns += 1 end)

			return show(condition, function() createResource("component") end, function() createResource("fallback") end)
		end)

		asserts.eq(alive, 2)

		failing = true

		local success, err = pcall(setVisible, not scenario.from)

		asserts.eq(success, false)
		asserts.eq(err, `{scenario.failure} failed`)
		asserts.eq(alive, 0)

		failing = false
		conditionRuns = 0
		siblingRuns = 0

		setValue(1)
		setVisible(scenario.from)

		asserts.eq(conditionRuns, 0)
		asserts.eq(siblingRuns, 1)
		asserts.eq(alive, 0)

		root:destroy()
	end
end)

test.case("a component cleanup cannot hide or replace the error of its condition", function(asserts)

	for _,cleanupFails in { false, true } do

		local visible, setVisible = signal(true)
		local failing = false
		local created = 0

		local function condition(): boolean
			local value = visible()

			if failing then
				failing = false
				error("condition failed", 0)
			end

			return value
		end

		local function component()
			created += 1

			Fove.onCleanup(function()
				if cleanupFails then error("cleanup failed", 0) end

				setVisible(true)
			end)
		end

		local root = mount(nil:: any, function() return show(condition, component, component) end)

		failing = true

		local success, err = pcall(setVisible, false)

		asserts.eq(success, false)
		asserts.eq(err, "condition failed")

		setVisible(false)

		asserts.eq(created, 1)

		root:destroy()
	end
end)

test.case("a shown component that destroys the root leaves nothing behind", function(asserts)

	local visible, setVisible = signal(false)
	local alive = 0
	local root: { destroy: (self: any) -> () }? = nil

	local function component()
		alive += 1

		Fove.onCleanup(function() alive -= 1 end)

		if root then root:destroy() end
	end

	root = mount(nil:: any, function() return show(visible, component) end)

	setVisible(true)

	asserts.eq(alive, 0)
end)

test.case("show rejects a condition that is not a function", function(asserts)

	local success, err = pcall(show:: any, true, function() end)

	asserts.eq(success, false)
	asserts.strContains(tostring(err), "show condition must be a function")
end)