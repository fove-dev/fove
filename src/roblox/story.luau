--!strict

local signal = require(`../core/signal`)
local batch = require(`../core/batch`)
local onCleanup = require(`../core/onCleanup`)
local mount = require(`./mount`)

type Controls = { [string]: any }
type Update = (values: Controls) -> ()
type Component = (controls: Controls) -> ...mount.Children?

-- UI Labs reads these names, so they cannot change
type Props = {
	target: Instance,
	controls: Controls,
	converted: Controls,
	subscribe: (listener: Update) -> () -> (),
}

export type Story = {
	controls: Controls,
	render: (props: Props) -> () -> (),
}

local function bind(converted: Controls, values: Controls): (Controls, Update)

	local getters: Controls = {}
	local setters: { [string]: (value: any) -> () } = {}

	for name, control in converted do

		if control.EntryType == 'ControlGroup' then
			getters[name], setters[name] = bind(control.Controls, values[name])
			continue
		end

		getters[name], setters[name] = signal(values[name])
	end

	return getters, function(newValues: Controls): ()

		for name, set in setters do set(newValues[name]) end
	end
end

local function story(component: Component): (controls: Controls) -> Story

	local function render(props: Props): () -> ()
		local controls, update = bind(props.converted, props.controls)

		local root = mount(props.target, function()

			onCleanup(props.subscribe(function(values)

				batch(function() update(values) end)
			end))

			return component(controls)
		end)

		return function() root:destroy() end
	end

	return function(controls: Controls): Story return { controls = controls, render = render } end
end

return story