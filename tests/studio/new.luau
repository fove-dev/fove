--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage')
local Fove = require(ReplicatedStorage.Modules.Fove)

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

return cases