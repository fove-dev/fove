--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local signal = Fove.signal
local effect = Fove.effect
local batch = Fove.batch
local mount = Fove.mount
local match = Fove.match

local function createLog(): ({ string }, (name: string) -> () -> ())

	local events: { string } = {}

	return events, function(name)
		return function()
			table.insert(events, `+{name}`)

			Fove.onCleanup(function() table.insert(events, `-{name}`) end)
		end
	end
end

test.case("match shows the component of the current value", function(asserts)

	local page, setPage = signal("Shop")
	local events, create = createLog()

	local root = mount(nil:: any, function()

		return match(page, { Shop = create("shop"), Settings = create("settings") })
	end)

	setPage("Settings")
	setPage("Settings")
	root:destroy()
	setPage("Shop")

	asserts.eq(table.concat(events, ","), "+shop,-shop,+settings,-settings")
end)

test.case("cases that share a component create it again when the value changes", function(asserts)

	local page, setPage = signal("Shop")
	local events, create = createLog()
	local component = create("page")

	local root = mount(nil:: any, function() return match(page, { Shop = component, Inventory = component }) end)

	setPage("Inventory")

	asserts.eq(table.concat(events, ","), "+page,-page,+page")

	root:destroy()
end)

test.case("values without a case keep the same fallback", function(asserts)

	local page, setPage = signal(nil:: string?)
	local events, create = createLog()

	local root = mount(nil:: any, function() return match(page, { Shop = create("shop") }, create("fallback")) end)

	setPage("Unknown")
	setPage("Missing")
	setPage(nil)

	asserts.eq(table.concat(events, ","), "+fallback")

	setPage("Shop")
	setPage("Unknown")

	asserts.eq(table.concat(events, ","), "+fallback,-fallback,+shop,-shop,+fallback")

	root:destroy()
end)

test.case("a value without a case shows nothing when there is no fallback", function(asserts)

	local state, setState = signal("Playing":: string?)
	local events, create = createLog()

	local root = mount(nil:: any, function() return match(state, { Victory = create("victory") }) end)

	asserts.eq(#events, 0)

	setState("Victory")
	setState(nil)
	setState("Victory")

	asserts.eq(table.concat(events, ","), "+victory,-victory,+victory")

	root:destroy()
end)

test.case("false can be a case", function(asserts)

	local enabled, setEnabled = signal(false:: boolean?)
	local events, create = createLog()

	local root = mount(nil:: any, function()

		return match(enabled, { [true] = create("on"), [false] = create("off") }, create("fallback"))
	end)

	setEnabled(true)
	setEnabled(false)
	setEnabled(nil)

	asserts.eq(table.concat(events, ","), "+off,-off,+on,-on,+off,-off,+fallback")

	root:destroy()
end)

test.case("a batch only creates the component of its final value", function(asserts)

	local page, setPage = signal("Shop")
	local events, create = createLog()

	local root = mount(nil:: any, function()

		return match(page, { Shop = create("shop"), Settings = create("settings"), Inventory = create("inventory") })
	end)

	batch(function()
		setPage("Settings")
		setPage("Shop")
	end)

	asserts.eq(table.concat(events, ","), "+shop")

	batch(function()
		setPage("Settings")
		setPage("Inventory")
	end)

	asserts.eq(table.concat(events, ","), "+shop,-shop,+inventory")

	root:destroy()
end)

test.case("reads in a matched component do not create it again", function(asserts)

	local name, setName = signal("First")
	local created = 0

	local root = mount(nil:: any, function()

		return match(function() return 1 end, { function() name(); created += 1 end })
	end)

	setName("Second")

	asserts.eq(created, 1)

	root:destroy()
end)

test.case("replaced components never observe the value that replaced them", function(asserts)

	local page, setPage = signal("Shop")
	local observed = {}

	local function component()

		effect(function() table.insert(observed, page()) end)
	end

	local root = mount(nil:: any, function() return match(page, { Shop = component }) end)

	setPage("Settings")

	asserts.eq(table.concat(observed, ","), "Shop")

	root:destroy()
end)

test.case("a match update that fails disposes its content and keeps the rest of the root", function(asserts)

	local scenarios = {
		{ failure = "value", from = "Shop", to = "Settings" },
		{ failure = "Settings", from = "Shop", to = "Settings" },
		{ failure = "fallback", from = "Shop", to = "Unknown" },
		{ failure = "Shop cleanup", from = "Shop", to = "Settings" },
		{ failure = "fallback cleanup", from = "Unknown", to = "Shop" },
	}

	for _,scenario in scenarios do

		local page, setPage = signal(scenario.from)
		local value, setValue = signal(0)
		local failing = false
		local alive = 0
		local siblingRuns = 0

		local function failAt(source: string)

			if failing and source == scenario.failure then error(`{source} failed`, 0) end
		end

		local function create(name: string): () -> ()
			return function()
				failAt(name)
				alive += 1

				Fove.onCleanup(function()
					alive -= 1

					failAt(`{name} cleanup`)
				end)
			end
		end

		local function getPage(): string
			failAt("value")

			return page()
		end

		local root = mount(nil:: any, function()
			effect(function() value(); siblingRuns += 1 end)

			return match(getPage, { Shop = create("Shop"), Settings = create("Settings") }, create("fallback"))
		end)

		asserts.eq(alive, 1)

		failing = true

		local success, err = pcall(setPage, scenario.to)

		asserts.eq(success, false)
		asserts.eq(err, `{scenario.failure} failed`)
		asserts.eq(alive, 0)

		failing = false
		siblingRuns = 0

		setValue(1)
		setPage(scenario.from)

		asserts.eq(siblingRuns, 1)
		asserts.eq(alive, 0)

		root:destroy()
	end
end)

test.case("a value that fails before reading anything stops its match", function(asserts)

	local page, setPage = signal("Shop")
	local events, create = createLog()
	local reads = 0

	local function getPage(): string
		reads += 1
		if reads == 2 then error("value failed", 0) end

		return page()
	end

	local root = mount(nil:: any, function()

		return match(getPage, { Shop = create("shop"), Settings = create("settings") })
	end)

	local success, err = pcall(setPage, "Settings")

	asserts.eq(success, false)
	asserts.eq(err, "value failed")

	setPage("Shop")

	asserts.eq(reads, 2)
	asserts.eq(table.concat(events, ","), "+shop,-shop")

	root:destroy()
end)

test.case("a component cleanup that changes the value only creates the final case", function(asserts)

	local page, setPage = signal("Shop")
	local events, create = createLog()

	local function Shop()

		Fove.onCleanup(function() setPage("Inventory") end)
	end

	local root = mount(nil:: any, function()

		return match(page, { Shop = Shop, Settings = create("settings"), Inventory = create("inventory") })
	end)

	setPage("Settings")

	asserts.eq(table.concat(events, ","), "+inventory")

	root:destroy()
end)

test.case("a cleanup registered by a component cleanup fails the update that removed it", function(asserts)

	local page, setPage = signal("Shop")
	local events, create = createLog()

	local function Shop()
		Fove.onCleanup(function()

			Fove.onCleanup(function() error("cleanup failed", 0) end)
		end)
	end

	local root = mount(nil:: any, function() return match(page, { Shop = Shop, Settings = create("settings") }) end)

	local success, err = pcall(setPage, "Settings")

	asserts.eq(success, false)
	asserts.eq(err, "cleanup failed")
	asserts.eq(#events, 0)

	root:destroy()
end)

test.case("a matched component that destroys the root leaves nothing behind", function(asserts)

	local page, setPage = signal("Shop")
	local events, create = createLog()
	local root: any = nil

	local function Settings()
		create("settings")()

		if root then root:destroy() end
	end

	root = mount(nil:: any, function() return match(page, { Shop = create("shop"), Settings = Settings }) end)

	setPage("Settings")
	setPage("Shop")

	asserts.eq(table.concat(events, ","), "+shop,-shop,+settings,-settings")
end)

test.case("a component cleanup that destroys the root stops the match update", function(asserts)

	local page, setPage = signal("Shop")
	local events, create = createLog()
	local root: any = nil

	local function Shop()

		Fove.onCleanup(function() if root then root:destroy() end end)
	end

	root = mount(nil:: any, function() return match(page, { Shop = Shop, Settings = create("settings") }) end)

	setPage("Settings")

	asserts.eq(#events, 0)
end)

test.case("match rejects invalid arguments", function(asserts)

	local success, err = pcall(match:: any, "Shop", {})

	asserts.eq(success, false)
	asserts.strContains(tostring(err), "match value must be a function")

	success, err = pcall(match:: any, function() return "Shop" end)

	asserts.eq(success, false)
	asserts.strContains(tostring(err), "match cases must be a table")
end)