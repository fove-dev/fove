--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local signal = Fove.signal
local effect = Fove.effect
local mount = Fove.mount
local each = Fove.each

type Item = { id: string, amount: number }

local function getId(item: Item): string

	return item.id
end

local function createLog<T>(describe: (item: T) -> string): ({ string }, (item: () -> T, index: () -> number) -> ())

	local events: { string } = {}

	return events, function(item, index)

		local name = describe(item())

		table.insert(events, `+{name}`)

		effect(function() table.insert(events, `{describe(item())}={index()}`) end)
		Fove.onCleanup(function() table.insert(events, `-{name}`) end)
	end
end

local function takeEvents(events: { string }): string

	local result = table.concat(events, " ")
	table.clear(events)

	return result
end

test.case("each creates new items and removes only the missing ones", function(asserts)

	local names, setNames = signal { "a", "b", "c" }
	local events, component = createLog(function(name: string) return name end)

	local root = mount(nil:: any, function() return each(names, component) end)
	asserts.eq(takeEvents(events), "+a a=1 +b b=2 +c c=3")

	setNames { "a", "b", "d" }
	asserts.eq(takeEvents(events), "-c +d d=3")

	setNames {}
	asserts.eq(takeEvents(events), "-d -b -a")

	root:destroy()
	asserts.eq(takeEvents(events), "")
end)

test.case("each keeps moved items and updates their index", function(asserts)

	local names, setNames = signal { "a", "b", "c" }
	local events, component = createLog(function(name: string) return name end)

	local root = mount(nil:: any, function() return each(names, component) end)
	takeEvents(events)

	setNames { "c", "b", "a" }
	asserts.eq(takeEvents(events), "a=3 c=1")

	root:destroy()
end)

test.case("a new table with the same key updates the item without creating it again", function(asserts)

	local items, setItems = signal { { id = "sword", amount = 1 }, { id = "potion", amount = 5 } }
	local events, component = createLog(function(item: Item) return `{item.id}:{item.amount}` end)

	local root = mount(nil:: any, function() return each(items, component, getId) end)
	takeEvents(events)

	setItems { { id = "potion", amount = 4 }, { id = "sword", amount = 1 } }
	asserts.eq(takeEvents(events), "sword:1=2 potion:4=1")

	root:destroy()
end)

test.case("each identifies tables by reference when there is no key function", function(asserts)

	local first = { id = "sword", amount = 1 }
	local second = { id = "sword", amount = 2 }

	local items, setItems = signal { first, second }
	local events, component = createLog(function(item: Item) return tostring(item.amount) end)

	local root = mount(nil:: any, function() return each(items, component) end)
	asserts.eq(takeEvents(events), "+1 1=1 +2 2=2")

	setItems { second, { id = "sword", amount = 1 } }
	asserts.eq(takeEvents(events), "-1 +1 1=2 2=1")

	root:destroy()
end)

test.case("invalid lists fail without creating items and remove the current ones", function(asserts)

	local scenarios: { { list: any, message: string } } = {
		{ list = { { id = "a" }, { id = "a" } }, message = "a appears more than once" },
		{ list = { { id = "a" }, {} }, message = "cannot be nil or NaN" },
		{ list = { { id = 0 / 0 } }, message = "cannot be nil or NaN" },
		{ list = { first = { id = "a" } }, message = "a list without gaps" },
		{ list = { [1] = { id = "a" }, [3] = { id = "c" } }, message = "a list without gaps" },
		{ list = "text", message = "a list without gaps" },
	}

	for _,scenario in scenarios do

		local items, setItems = signal { { id = "old", amount = 1 } }
		local events, component = createLog(getId)

		local root = mount(nil:: any, function() return each(items, component, getId) end)
		takeEvents(events)

		local success, err = pcall(setItems, scenario.list)

		asserts.eq(success, false)
		asserts.strContains(tostring(err), scenario.message)
		asserts.eq(takeEvents(events), "-old")

		root:destroy()
		asserts.eq(takeEvents(events), "")
	end
end)

test.case("reads in a component or a key function do not update the list", function(asserts)

	local items = signal { { id = "a", amount = 1 } }
	local value, setValue = signal(0)
	local created = 0
	local keyReads = 0

	local root = mount(nil:: any, function()

		return each(items, function() value(); created += 1 end, function(item)
			value()

			keyReads += 1

			return item.id
		end)
	end)

	setValue(1)

	asserts.eq(created, 1)
	asserts.eq(keyReads, 1)

	root:destroy()
end)

test.case("removed items never observe the update that removed them", function(asserts)

	local items, setItems = signal { "a", "b" }
	local seen = {}

	local function component(_item: () -> string, index: () -> number)

		effect(function() table.insert(seen, items()[index()]) end)
	end

	local root = mount(nil:: any, function() return each(items, component) end)

	setItems { "a" }

	asserts.eq(table.concat(seen, ","), "a,b,a")

	root:destroy()
end)

test.case("destroying a root disposes the items in reverse order and stops the list", function(asserts)

	local names, setNames = signal { "a", "b", "c" }
	local events, component = createLog(function(name: string) return name end)

	local root = mount(nil:: any, function() return each(names, component) end)
	takeEvents(events)

	root:destroy()
	setNames { "d" }

	asserts.eq(takeEvents(events), "-c -b -a")
end)

test.case("a cleanup that fails does not stop the removal of other items", function(asserts)

	local names, setNames = signal { "a", "b", "c" }
	local cleanups = 0

	local function component(item: () -> string)
		local name = item()

		Fove.onCleanup(function()
			cleanups += 1

			error(`{name} failed`, 0)
		end)
	end

	mount(nil:: any, function() return each(names, component) end)

	local success, err = pcall(setNames, {}:: { string })

	asserts.eq(success, false)
	asserts.eq(err, "c failed")
	asserts.eq(cleanups, 3)
end)

test.case("an update that fails removes every item and keeps the rest of the root", function(asserts)

	local scenarios = {
		{ list = { "b", "b" }, message = "each keys must be unique, but b appears more than once" },
		{ list = { "c", "x", "boom" }, message = "component failed" },
		{ list = { "b", "a" }, message = "cleanup failed" },
		{ list = { "stop" }, message = "items failed" },
	}

	for _,scenario in scenarios do

		local names, setNames = signal { "a", "b", "c" }
		local value, setValue = signal(0)
		local created = 0
		local alive = 0
		local runs = 0
		local staleReads = 0

		local function items(): { string }
			local list = names()
			if list[1] == "stop" then error("items failed", 0) end

			return list
		end

		local function component(item: () -> string, index: () -> number)
			local name = item()
			if name == "boom" then error("component failed", 0) end

			created += 1
			alive += 1

			effect(function() if names()[index()] ~= item() then staleReads += 1 end end)

			Fove.onCleanup(function()
				alive -= 1

				if name == "c" then error("cleanup failed", 0) end
			end)
		end

		local root = mount(nil:: any, function()

			effect(function() value(); runs += 1 end)

			return each(items, component)
		end)

		local success, err = pcall(setNames, scenario.list)

		asserts.eq(success, false)
		asserts.eq(err, scenario.message)
		asserts.eq(alive, 0)
		asserts.eq(staleReads, 0)

		created = 0
		setNames { "d" }
		setValue(1)

		asserts.eq(created, 0)
		asserts.eq(runs, 2)

		root:destroy()
	end
end)

test.case("a failing cleanup registered while reading the list removes every item", function(asserts)

	for _,source in { "items", "getKey" } do

		local names, setNames = signal { "a", "b" }
		local alive = 0

		local function failOnCleanup(caller: string)
			if caller ~= source then return end

			Fove.onCleanup(function() error("cleanup failed", 0) end)
		end

		local function component()
			alive += 1

			Fove.onCleanup(function() alive -= 1 end)
		end

		mount(nil:: any, function()

			return each(
				function()
					failOnCleanup("items")

					return names()
				end,
				component,
				function(name)
					failOnCleanup("getKey")

					return name
				end
			)
		end)

		asserts.eq(alive, 2)

		local success, err = pcall(setNames, { "a" })

		asserts.eq(success, false)
		asserts.eq(err, "cleanup failed")
		asserts.eq(alive, 0)
	end
end)

test.case("an update that fails disposes the resources created while reading the list", function(asserts)

	local scenarios = {
		{ list = { "a", "a" }, message = "each keys must be unique, but a appears more than once" },
		{ list = { "a", "boom" }, message = "component failed" },
		{ list = { "stop" }, message = "items failed" },
	}

	for _,scenario in scenarios do

		local names, setNames = signal { "a", "b" }
		local value, setValue = signal(0)
		local open = 0
		local runs = 0

		local function createResource()
			open += 1

			effect(function() value(); runs += 1 end)
			Fove.onCleanup(function() open -= 1 end)
		end

		local function items(): { string }
			createResource()

			local list = names()
			if list[1] == "stop" then error("items failed", 0) end

			return list
		end

		local function component(item: () -> string)

			if item() == "boom" then error("component failed", 0) end
		end

		local root = mount(nil:: any, function()

			return each(items, component, function(name)
				createResource()

				return name
			end)
		end)

		asserts.eq(open, 3)

		local success, err = pcall(setNames, scenario.list)

		asserts.eq(success, false)
		asserts.eq(err, scenario.message)
		asserts.eq(open, 0)

		runs = 0
		setValue(1)

		asserts.eq(runs, 0)

		root:destroy()

		asserts.eq(open, 0)
	end
end)

test.case("items that fail before reading anything stop their list", function(asserts)

	local items, setItems = signal { "a" }
	local events, component = createLog(function(item: string) return item end)
	local reads = 0

	local function getItems(): { string }
		reads += 1
		if reads == 2 then error("items failed", 0) end

		return items()
	end

	local root = mount(nil:: any, function() return each(getItems, component) end)

	local success, err = pcall(setItems, { "b" })

	asserts.eq(success, false)
	asserts.eq(err, "items failed")

	setItems { "c" }

	asserts.eq(reads, 2)
	asserts.eq(table.concat(events, ","), "+a,a=1,-a")

	root:destroy()
end)

test.case("an initial list that fails disposes the whole mount", function(asserts)

	local scenarios = {
		{ list = { "a", "a" }, message = "each keys must be unique, but a appears more than once" },
		{ list = { "a", "boom" }, message = "component failed" },
		{ list = { "stop" }, message = "items failed" },
	}

	for _,scenario in scenarios do

		local alive = 1

		local function items(): { string }
			if scenario.list[1] == "stop" then error("items failed", 0) end

			return scenario.list
		end

		local function component(item: () -> string)
			if item() == "boom" then error("component failed", 0) end

			alive += 1

			Fove.onCleanup(function() alive -= 1 end)
		end

		local success, err = pcall(mount, nil:: any, function()
			Fove.onCleanup(function() alive -= 1 end)

			return each(items, component)
		end)

		asserts.eq(success, false)
		asserts.eq(tostring(err), scenario.message)
		asserts.eq(alive, 0)
	end
end)

test.case("a component that destroys the root leaves no items behind", function(asserts)

	local names, setNames = signal { "a" }
	local created = 0
	local cleanups = 0
	local root: { destroy: (self: any) -> () }? = nil

	local function component(item: () -> string)
		created += 1

		Fove.onCleanup(function() cleanups += 1 end)

		if item() == "b" and root then root:destroy() end
	end

	root = mount(nil:: any, function() return each(names, component) end)

	setNames { "a", "b", "c" }

	asserts.eq(created, 2)
	asserts.eq(cleanups, 2)
end)

test.case("a cleanup that destroys the root stops the update", function(asserts)

	local names, setNames = signal { "a" }
	local created = 0
	local root: { destroy: (self: any) -> () }? = nil

	local function component()
		created += 1

		Fove.onCleanup(function() if root then root:destroy() end end)
	end

	root = mount(nil:: any, function() return each(names, component) end)

	setNames { "b" }

	asserts.eq(created, 1)
end)

test.case("a cleanup that destroys the root between two creations stops the update", function(asserts)

	local names, setNames = signal { "a" }
	local created = 0
	local root: { destroy: (self: any) -> () }? = nil

	local function component(item: () -> string)
		created += 1

		Fove.onCleanup(function() if root then root:destroy() end end)

		if item() == "b" then setNames { "c" } end
	end

	root = mount(nil:: any, function() return each(names, component) end)

	setNames { "a", "b", "c" }

	asserts.eq(created, 2)
end)

test.case("a cleanup that changes the list only creates the final items", function(asserts)

	local names, setNames = signal { "a", "b" }
	local events: { string } = {}

	local function component(item: () -> string)
		local name = item()
		table.insert(events, `+{name}`)

		Fove.onCleanup(function()
			table.insert(events, `-{name}`)

			if name == "a" then setNames { "d" } end
			if name == "b" then setNames { "e" } end
		end)
	end

	local root = mount(nil:: any, function() return each(names, component) end)

	setNames { "b", "c" }
	asserts.eq(takeEvents(events), "+a +b -a -b +e")

	root:destroy()
end)

test.case("a component can change the list while it is created", function(asserts)

	local names, setNames = signal { "a" }
	local events, component = createLog(function(name: string) return name end)

	local root = mount(nil:: any, function()
		return each(names, function(item, index)
			component(item, index)

			if #names() == 1 then setNames { "b", "a" } end
		end)
	end)

	asserts.eq(takeEvents(events), "+a a=1 +b b=1 a=2")

	root:destroy()
end)

test.case("a component that changes the list only creates the final items", function(asserts)

	local names, setNames = signal { "a", "b", "c" }
	local events, component = createLog(function(name: string) return name end)

	local root = mount(nil:: any, function()
		return each(names, function(item, index)
			component(item, index)

			if item() == "a" then setNames { "c", "d" } end
		end)
	end)

	asserts.eq(takeEvents(events), "+a a=1 -a +c c=1 +d d=2")

	root:destroy()
end)

test.case("components can change a list more often than the update limit", function(asserts)

	local list: { number } = {}
	for index = 1, 1100 do list[index] = index end

	local items, setItems = signal(list)
	local created = 0

	local root = mount(nil:: any, function()
		return each(items, function()
			created += 1

			setItems(table.clone(items()))
		end)
	end)

	asserts.eq(created, 1100)

	root:destroy()
end)

test.case("each rejects items that are not a function", function(asserts)

	local success, err = pcall(each:: any, { "a" }, function() end)

	asserts.eq(success, false)
	asserts.strContains(tostring(err), "each items must be a function")
end)