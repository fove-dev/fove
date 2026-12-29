--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage')

local Fove = require(ReplicatedStorage.Modules.Fove)

local signal = Fove.signal
local mount = Fove.mount
local show = Fove.show
local each = Fove.each
local new = Fove.new

type Case = { name: string, run: () -> () }
type Item = { id: string, amount: number }

local cases: { Case } = {}

local function case(name: string, run: () -> ()): ()

	table.insert(cases, { name = name, run = run })
end

local function getId(item: Item): string

	return item.id
end

local function getNames(parent: Instance): string

	local names = {}
	for _,child in parent:GetChildren() do table.insert(names, child.Name) end

	return table.concat(names, ",")
end

case("each keeps the instances of items with the same key", function()

	local items, setItems = signal { { id = "sword", amount = 1 }, { id = "potion", amount = 5 } }
	local target = Instance.new('Folder')

	local function Slot(item: () -> Item, index: () -> number)

		return new 'TextLabel' {
			Name = item().id,
			Text = function() return tostring(item().amount) end,
			LayoutOrder = index,
		}
	end

	local root = mount(target, function()

		return new 'Frame' {
			children = { new 'UIListLayout' { Name = "Layout" }, each(items, Slot, getId) },
		}
	end)

	local frame = target:GetChildren()[1]
	assert(getNames(frame) == "Layout,sword,potion", "the items should follow the list")

	local potion = frame:FindFirstChild("potion"):: TextLabel

	setItems { { id = "potion", amount = 4 }, { id = "shield", amount = 1 } }

	assert(frame:FindFirstChild("potion") == potion, "the instance should be preserved")
	assert(potion.Text == "4" and potion.LayoutOrder == 1, "the instance should follow its item")
	assert(getNames(frame) == "Layout,potion,shield", "only the missing item should be removed")

	root:destroy()
	assert(#target:GetChildren() == 0, "the tree should be removed")

	target:Destroy()
end)

case("each accepts several instances per item and dynamic children", function()

	local names, setNames = signal { "a", "b" }
	local visible, setVisible = signal(true)
	local target = Instance.new('Folder')

	local function component(name: () -> string)

		return {
			new 'Folder' { Name = name() },
			show(visible, function() return new 'Folder' { Name = `{name()}Detail` } end),
		}
	end

	local root = mount(target, function() return each(names, component) end)
	assert(getNames(target) == "a,aDetail,b,bDetail", "every instance should be attached")

	setVisible(false)
	assert(getNames(target) == "a,b", "the nested show should follow its condition")

	setNames { "b" }
	assert(getNames(target) == "b", "every instance of the item should be removed")

	root:destroy()
	target:Destroy()
end)

case("an update that fails removes only the instances of its list", function()

	local names, setNames = signal { "a", "b" }
	local target = Instance.new('Folder')

	local function component(name: () -> string)
		if name() == "boom" then error("component failed", 0) end

		return new 'Folder' { Name = name() }
	end

	local root = mount(target, function()

		return { new 'Folder' { Name = "Title" }, each(names, component) }
	end)

	local success, err = pcall(setNames, { "b", "c", "boom" })

	assert(not success, "the update should fail")
	assert(err == "component failed", "the original error should be preserved")
	assert(getNames(target) == "Title", "only the list should be removed")

	root:destroy()
	assert(#target:GetChildren() == 0, "the root should still be destroyed")

	target:Destroy()
end)

return cases