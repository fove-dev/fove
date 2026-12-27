--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage')
local Fove = require(ReplicatedStorage.Modules.Fove)

local signal = Fove.signal
local mount = Fove.mount
local new = Fove.new

type Case = { name: string, run: () -> () }

local cases: { Case } = {}

local function case(name: string, run: () -> ()): ()

	table.insert(cases, { name = name, run = run })
end

case("new creates static instances without a Parent outside a mount", function()

	local frame = new 'Frame' { Name = "Static" }

	assert(frame.ClassName == 'Frame', "the class should be respected")
	assert(frame.Name == "Static", "properties should be applied")
	assert(frame.Parent == nil, "instances should not be parented by default")

	frame:Destroy()
end)

case("new respects an explicit Parent", function()

	local holder = Instance.new('Folder')

	local frame = new 'Frame' {
		Name = "Child",
		Parent = holder,
	}

	assert(frame.Parent == holder, "explicit Parent should be applied")
	assert(frame.Name == "Child", "other properties should be applied")

	holder:Destroy()
end)

case("new destroys the instance and preserves the error when a property fails", function()

	local holder = Instance.new('Folder')

	local success, err = pcall(function()

		new 'Frame' {
			Parent = holder,
			NotAProperty = true,
		}
	end)

	assert(not success, "new should fail")
	assert(string.find(tostring(err), "NotAProperty", 1, true) ~= nil, "the original error should be preserved")
	assert(#holder:GetChildren() == 0, "the failed instance must never be parented")

	holder:Destroy()
end)

case("reactive properties apply the current value and follow updates", function()

	local text, setText = signal("First")
	local label: TextLabel

	local root = mount(nil:: any, function()

		label = new 'TextLabel' { Text = text }:: TextLabel
	end)

	assert(label.Text == "First", "the initial value should be applied")

	setText("Second")
	assert(label.Text == "Second", "updates should be applied")

	root:destroy()
end)

case("reactive Parent moves the instance", function()

	local first = Instance.new('Folder')
	local second = Instance.new('Folder')
	local parent, setParent = signal(first)

	local root = mount(nil:: any, function()

		new 'Frame' { Parent = parent }
	end)

	assert(#first:GetChildren() == 1, "the initial Parent should be applied")

	setParent(second)

	assert(#first:GetChildren() == 0, "the instance should leave the previous Parent")
	assert(#second:GetChildren() == 1, "the instance should move to the new Parent")

	root:destroy()

	assert(#second:GetChildren() == 0, "the instance should be destroyed with its root")

	first:Destroy()
	second:Destroy()
end)

case("destroying a root stops reactive properties", function()

	local text, setText = signal("First")
	local runs = 0

	local root = mount(nil:: any, function()

		new 'TextLabel' { Text = function() runs += 1; return text() end }
	end)

	assert(runs == 1, "the binding should run once")

	root:destroy()

	setText("Second")
	assert(runs == 1, "bindings should stop after the root is destroyed")
end)

case("failed construction disposes reactive properties and preserves the error", function()

	local text, setText = signal("First")
	local runs = 0
	local expectedError = "Parent getter failed"

	-- Parent is applied last, so the Text binding exists when it fails
	local success, err = pcall(mount, nil:: any, function()

		new 'TextLabel' {
			Text = function() runs += 1; return text() end,
			Parent = function() error(expectedError, 0) end,
		}
	end)

	assert(not success, "new should fail")
	assert(tostring(err) == expectedError, "the original error should be preserved")
	assert(runs == 1, "the binding should run once before the failure")

	setText("Second")
	assert(runs == 1, "the binding should be disposed")
end)

case("reactive properties without an owner fail before running", function()

	local runs = 0

	local success, err = pcall(function()

		new 'TextLabel' { Text = function() runs += 1; return "Text" end }
	end)

	assert(not success, "new should fail")
	assert(string.find(tostring(err), "without an owner", 1, true) ~= nil, "the error should explain the missing owner")
	assert(runs == 0, "the getter should never run")
end)

case("callback members receive the function outside an owner", function()

	local bindable = new 'BindableFunction' {
		OnInvoke = function(value: number) return value * 2 end,
	}:: BindableFunction

	assert(bindable:Invoke(2) == 4, "the callback should be assigned instead of bound")

	bindable:Destroy()
end)

case("callback members receive the function inside an owner", function()

	local bindable: BindableFunction

	local root = mount(nil:: any, function()

		bindable = new 'BindableFunction' { OnInvoke = function() return "Invoked" end }:: BindableFunction
	end)

	assert(bindable:Invoke() == "Invoked", "the callback should be assigned instead of bound")

	root:destroy()
end)

return cases