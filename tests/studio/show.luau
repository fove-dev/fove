--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage')
local Fove = require(ReplicatedStorage.Modules.Fove)

local signal = Fove.signal
local mount = Fove.mount
local show = Fove.show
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

case("show adds and removes its instances among the children", function()

	local visible, setVisible = signal(true)
	local target = Instance.new('Folder')

	local root = mount(target, function()

		return new 'Folder' {
			children = {
				new 'Folder' { Name = "First" },
				show(visible, function() return new 'Folder' { Name = "Shop" } end),
				new 'Folder' { Name = "Last" },
			},
		}
	end)

	local folder = target:GetChildren()[1]
	assert(getNames(folder) == "First,Shop,Last", "the initial children should follow the list")

	setVisible(false)
	assert(getNames(folder) == "First,Last", "only the hidden instance should be removed")

	setVisible(true)
	assert(folder:FindFirstChild("Shop"), "the instance should be created again")

	root:destroy()
	assert(#target:GetChildren() == 0, "the tree should be removed")

	target:Destroy()
end)

case("show can be the only child or the result of a mount", function()

	local visible, setVisible = signal(false)
	local target = Instance.new('Folder')

	local function Shop()

		return new 'Folder' { Name = "Shop", children = show(visible, function() return new 'Folder' { Name = "Item" } end) }
	end

	local function Closed()

		return { new 'Folder' { Name = "Closed" }, new 'Folder' { Name = "Sign" } }
	end

	local root = mount(target, function() return show(visible, Shop, Closed) end)
	assert(getNames(target) == "Closed,Sign", "the fallback should be attached")

	setVisible(true)
	assert(getNames(target) == "Shop", "the component should replace the fallback")
	assert(getNames(target:GetChildren()[1]) == "Item", "the nested show should be attached")

	root:destroy()
	target:Destroy()
end)

case("show reuses instances created outside its component", function()

	local visible, setVisible = signal(true)
	local target = Instance.new('Folder')
	local external = Instance.new('Folder')

	local root = mount(target, function() return show(visible, function() return external end) end)

	setVisible(false)
	assert(external.Parent == nil, "the instance should be detached")

	setVisible(true)
	assert(table.find(target:GetChildren(), external), "the same instance should be attached again")

	root:destroy()
	target:Destroy()
	external:Destroy()
end)

case("an instance cannot be a static child and the content of a show", function()

	local target = Instance.new('Folder')
	local shared = Instance.new('Folder')
	local dynamic = show(function() return true end, function() return shared end)

	for _,showFirst in { true, false } do

		local list: { any } = if showFirst then { dynamic, shared } else { shared, dynamic }

		for _,nested in { false, true } do

			local success, err = pcall(mount, target, function(): any

				return if nested then new 'Folder' { children = list } else list
			end)

			assert(not success, "mount should fail")
			assert(string.find(tostring(err), "already has a Parent", 1, true), `unexpected error: {err}`)
			assert(shared.Parent == nil, "the instance should be released")
			assert(#target:GetChildren() == 0, "nothing should stay attached")
		end
	end

	target:Destroy()
	shared:Destroy()
end)

case("a failed mount keeps the instances attached by another root", function()

	local target = Instance.new('Folder')
	local shared = Instance.new('Folder')
	local inner: { destroy: (self: any) -> () }? = nil

	local function component()

		inner = mount(target, function() return shared end)
	end

	local success, err = pcall(mount, target, function()

		return { show(function() return true end, component), shared }
	end)

	assert(not success, "the outer mount should fail")
	assert(string.find(tostring(err), "already has a Parent", 1, true), `unexpected error: {err}`)
	assert(shared.Parent == target, "the inner root should keep its instance")

	if inner then inner:destroy() end
	assert(#target:GetChildren() == 0, "the inner root should still release its instance")

	target:Destroy()
	shared:Destroy()
end)

case("show without an owner fails before creating its component", function()

	local created = 0
	local child = Instance.new('Folder')

	local success, err = pcall(function()

		new 'Folder' { children = { child, show(function() return true end, function() created += 1 end) } }
	end)

	assert(not success, "new should fail")
	assert(string.find(tostring(err), "without an owner", 1, true), "the error should explain the missing owner")
	assert(created == 0, "the component should not be created")
	assert(child.Parent == nil, "the other children should not be attached")

	child:Destroy()
end)

case("shown components are disposed when the construction fails", function()

	local visible, setVisible = signal(true)
	local shop: Instance
	local created = 0

	local function Shop()
		created += 1

		shop = new 'Folder' {}

		return shop
	end

	local success, err = pcall(mount, nil:: any, function()

		new 'Folder' {
			children = show(visible, Shop),
			Parent = function() error("Parent getter failed", 0) end,
		}
	end)

	assert(not success, "new should fail")
	assert(tostring(err) == "Parent getter failed", "the original error should be preserved")
	assert(shop.Parent == nil, "the component should be removed")

	setVisible(false)
	setVisible(true)
	assert(created == 1, "the condition should stop")
end)

case("a Destroying handler reads the last value of its removed component", function()

	local selected, setSelected = signal("Potion":: string?)
	local target = Instance.new('Folder')
	local removed: string? = nil

	local function Details(item: () -> string)

		return new 'Folder' {
			Destroying = function() removed = item() end,
		}
	end

	local root = mount(target, function() return show(selected, Details) end)

	setSelected(nil)
	setSelected("Shield")

	-- With deferred signals, the handler runs after the cleanup
	task.wait()
	assert(removed == "Potion", `the handler should read the last value, but read {removed}`)

	root:destroy()
	target:Destroy()
end)

case("an update that fails removes only the instances of its show", function()

	local visible, setVisible = signal(true)
	local target = Instance.new('Folder')

	local function Shop()
		Fove.onCleanup(function() error("cleanup failed", 0) end)

		return new 'Folder' { Name = "Shop" }
	end

	local function Closed()

		return new 'Folder' { Name = "Closed" }
	end

	local root = mount(target, function()

		return { new 'Folder' { Name = "Title" }, show(visible, Shop, Closed) }
	end)

	local success, err = pcall(setVisible, false)

	assert(not success, "the update should fail")
	assert(err == "cleanup failed", "the original error should be preserved")
	assert(getNames(target) == "Title", "only the content of the show should be removed")

	root:destroy()
	assert(#target:GetChildren() == 0, "the root should still be destroyed")

	target:Destroy()
end)

return cases