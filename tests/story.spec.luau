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