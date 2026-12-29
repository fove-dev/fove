--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage')
local Fove = require(ReplicatedStorage.Modules.Fove)

local signal = Fove.signal
local mount = Fove.mount
local match = Fove.match
local new = Fove.new

type Case = { name: string, run: () -> () }

local cases: { Case } = {}

local function case(name: string, run: () -> ()): ()

	table.insert(cases, { name = name, run = run })
end

local function getNames(parent: Instance): string

	local names = {}
	for _,child in parent:GetChildren() do table.insert(names, child.Name) end

	return table.concat(names, ",")
end

local function create(name: string): () -> Instance

	return function() return new 'Folder' { Name = name } end
end

case("match replaces its instances among the children", function()

	local page, setPage = signal("Shop":: string?)
	local target = Instance.new('Folder')

	local root = mount(target, function()

		return new 'Folder' {
			children = {
				new 'Folder' { Name = "Title" },
				match(page, { Shop = create("Shop"), Settings = create("Settings") }, create("NotFound")),
			},
		}
	end)

	local folder = target:GetChildren()[1]
	assert(getNames(folder) == "Title,Shop", "the initial case should be shown")

	setPage("Settings")
	assert(getNames(folder) == "Title,Settings", "the new case should replace the previous one")

	setPage("Unknown")

	local fallback = folder:FindFirstChild("NotFound")
	assert(getNames(folder) == "Title,NotFound", "a value without a case should show the fallback")

	setPage(nil)
	assert(folder:FindFirstChild("NotFound") == fallback, "the fallback should not be created again")

	root:destroy()
	assert(#target:GetChildren() == 0, "the tree should be removed")

	target:Destroy()
end)

case("match accepts enum items and can be the result of a mount", function()

	local input, setInput = signal(Enum.UserInputType.Touch)
	local target = Instance.new('Folder')

	local root = mount(target, function()

		return match(input, {
			[Enum.UserInputType.Touch] = create("Touch"),
			[Enum.UserInputType.Gamepad1] = create("Gamepad"),
		})
	end)

	assert(getNames(target) == "Touch", "the initial case should be shown")

	setInput(Enum.UserInputType.Gamepad1)
	assert(getNames(target) == "Gamepad", "the new case should replace the previous one")

	setInput(Enum.UserInputType.Keyboard)
	assert(#target:GetChildren() == 0, "a value without a case should show nothing")

	root:destroy()
	target:Destroy()
end)

return cases