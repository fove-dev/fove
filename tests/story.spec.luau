--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local effect = Fove.effect
local story = Fove.story

type Values = { [string]: any }

local function createProps(converted: Values, values: Values)

	local listener: ((values: Values) -> ())? = nil

	local props = {
		target = nil:: any,
		controls = values,
		converted = converted,

		subscribe = function(callback: (values: Values) -> ())
			listener = callback

			return function() listener = nil end
		end,
	}

	local function change(newValues: Values): boolean
		if listener == nil then return false end
		listener(newValues)

		return true
	end

	return props, change
end

test.case("story returns the table expected by UI Labs", function(asserts)

	local controls = { text = "Buy" }
	local result = story (function() end) (controls)

	asserts.eq(result.controls, controls)
	asserts.eq(type(result.render), 'function')
end)

test.case("story controls start with the current values and follow updates", function(asserts)

	local props, change = createProps({ text = {} }, { text = "Current" })
	local seen = {}

	local function component(controls: Values)
		effect(function() table.insert(seen, (controls.text())) end)
	end

	local result = story (component) { text = "Default" }
	local unmount = result.render(props)

	change({ text = "Updated" })

	asserts.eq(table.concat(seen, ","), "Current,Updated")

	unmount()
end)

test.case("story accepts a component without controls", function(asserts)

	local props = createProps({}, {})
	local runs = 0

	local result = story (function() runs += 1 end) {}
	local unmount = result.render(props)

	asserts.eq(next(result.controls), nil)
	asserts.eq(runs, 1)

	unmount()
end)

test.case("changing several controls updates an effect once", function(asserts)

	local props, change = createProps({ x = {}, y = {} }, { x = 1, y = 1 })
	local seen = {}

	local function component(controls: Values)
		effect(function() table.insert(seen, controls.x() + controls.y()) end)
	end

	local result = story (component) { x = 1, y = 1 }
	local unmount = result.render(props)

	change({ x = 2, y = 3 })

	asserts.eq(table.concat(seen, ","), "2,5")

	unmount()
end)

test.case("story controls support nested groups", function(asserts)

	local converted = { button = { EntryType = 'ControlGroup', Controls = { text = {} } } }
	local props, change = createProps(converted, { button = { text = "First" } })
	local seen = {}

	local function component(controls: Values)
		effect(function() table.insert(seen, (controls.button.text())) end)
	end

	local result = story (component) (converted)
	local unmount = result.render(props)

	change({ button = { text = "Second" } })

	asserts.eq(table.concat(seen, ","), "First,Second")

	unmount()
end)

test.case("closing a story runs its cleanups and stops listening to the controls", function(asserts)

	local props, change = createProps({ text = {} }, { text = "First" })
	local runs = 0
	local cleanups = 0

	local function component(controls: Values)
		effect(function() controls.text(); runs += 1 end)

		Fove.onCleanup(function() cleanups += 1 end)
	end

	local result = story (component) { text = "First" }
	local unmount = result.render(props)

	unmount()

	asserts.eq(cleanups, 1)
	asserts.eq(change({ text = "Second" }), false)
	asserts.eq(runs, 1)
end)

test.case("a story that fails to subscribe leaves nothing running", function(asserts)

	local props = createProps({}, {})
	local value, setValue = Fove.signal(0)
	local runs = 0

	props.subscribe = function(): () -> () error("subscribe failed", 0) end

	local result = story (function() effect(function() value(); runs += 1 end) end) {}
	local success, err = pcall(result.render, props)

	local previousRuns = runs
	setValue(1)

	asserts.eq(success, false)
	asserts.eq(err, "subscribe failed")
	asserts.eq(runs, previousRuns)
end)

test.case("a story that fails to unsubscribe still disposes its component", function(asserts)

	local props = createProps({}, {})
	local value, setValue = Fove.signal(0)
	local runs = 0
	local unsubscriptions = 0

	props.subscribe = function(): () -> ()

		return function(): () unsubscriptions += 1; error("unsubscribe failed", 0) end
	end

	local result = story (function() effect(function() value(); runs += 1 end) end) {}
	local unmount = result.render(props)

	local success, err = pcall(unmount)
	setValue(1)

	asserts.eq(success, false)
	asserts.eq(err, "unsubscribe failed")
	asserts.eq(runs, 1)

	unmount()

	asserts.eq(unsubscriptions, 1)
end)

test.case("closing a story unsubscribes even when a component cleanup fails", function(asserts)

	local props = createProps({}, {})
	local unsubscriptions = 0

	props.subscribe = function(): () -> ()

		return function(): () unsubscriptions += 1; error("unsubscribe failed", 0) end
	end

	local result = story (function() Fove.onCleanup(function() error("cleanup failed", 0) end) end) {}
	local success, err = pcall(result.render(props))

	asserts.eq(success, false)
	asserts.eq(err, "cleanup failed")
	asserts.eq(unsubscriptions, 1)
end)

test.case("a component that fails to render does not stay subscribed", function(asserts)

	local props, change = createProps({ text = {} }, { text = "First" })

	local result = story (function() error("render failed", 0) end) { text = "First" }
	local success, err = pcall(result.render, props)

	asserts.eq(success, false)
	asserts.eq(err, "render failed")
	asserts.eq(change({ text = "Second" }), false)
end)