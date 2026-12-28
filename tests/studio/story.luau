--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage')
local Fove = require(ReplicatedStorage.Modules.Fove)

local story = Fove.story
local new = Fove.new

type Case = { name: string, run: () -> () }

local cases: { Case } = {}

local function case(name: string, run: () -> ()): ()

	table.insert(cases, { name = name, run = run })
end

case("story renders into the target, follows its controls and cleans up", function()

	local target = Instance.new('Frame')
	local listener: ((values: { [string]: any }) -> ())? = nil

	local function component(controls)

		return new 'TextButton' { Text = controls.text }
	end

	local result = story (component) { text = "Buy" }

	local unmount = result.render({
		target = target,
		controls = { text = "Buy" },
		converted = { text = {} },

		subscribe = function(callback)
			listener = callback

			return function() listener = nil end
		end,
	})

	local button = target:FindFirstChildOfClass('TextButton')
	assert(button and button.Text == "Buy", "the component should use the initial value")
	assert(listener, "the story should listen to its controls")

	listener({ text = "Sell" })

	assert(target:FindFirstChildOfClass('TextButton') == button, "the component should not be created again")
	assert(button.Text == "Sell", "the component should follow the control")

	unmount()

	assert(#target:GetChildren() == 0, "closing the story should remove the component")
	assert(listener == nil, "closing the story should stop listening")

	target:Destroy()
end)

return cases