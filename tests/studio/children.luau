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

case("children are attached in order and nil entries are skipped", function()

	local first = new 'Frame' {}
	local last = new 'TextLabel' {}

	local frame = new 'Frame' { children = { first, nil, last } }
	local children = frame:GetChildren()

	assert(#children == 2, "only the instances should be attached")
	assert(children[1] == first and children[2] == last, "the order should be preserved")

	frame:Destroy()
end)

case("lists with large gaps keep the order of their indexes", function()

	local function createList(): { [number]: Instance }
		local list = {}

		for _,index in { 1, 3, 10, 12 } do list[index] = new 'Folder' { Name = tostring(index) } end

		return list
	end

	local function getOrder(parent: Instance): string
		local names = {}

		for _,child in parent:GetChildren() do table.insert(names, child.Name) end

		return table.concat(names, ",")
	end

	local target = Instance.new('Folder')
	local root = mount(target, function() return createList() end)
	local folder = new 'Folder' { children = createList() }

	assert(getOrder(target) == "1,3,10,12", "mount should follow the indexes")
	assert(getOrder(folder) == "1,3,10,12", "new should follow the indexes")

	root:destroy()
	target:Destroy()
	folder:Destroy()
end)

case("children accepts a single instance", function()

	local corner = new 'UICorner' {}
	local frame = new 'Frame' { children = corner }

	assert(corner.Parent == frame, "the child should be attached")

	frame:Destroy()
end)

case("children are attached before the Parent is applied", function()

	local holder = Instance.new('Folder')
	local child = new 'Frame' {}
	local parentOfChild: Instance? = nil

	local root = mount(nil:: any, function()

		new 'Frame' {
			children = child,

			Parent = function()
				parentOfChild = child.Parent

				return holder
			end,
		}
	end)

	assert(parentOfChild ~= nil, "the child should already be attached")

	root:destroy()
	holder:Destroy()
end)

case("attaching children does not fire event handlers", function()

	local runs = 0

	local frame = new 'Frame' {
		ChildAdded = function() runs += 1 end,
		children = { new 'Frame' {} },
	}

	task.wait()
	assert(runs == 0, "the declared children should not fire the handler")

	Instance.new('Frame').Parent = frame
	task.wait()
	assert(runs == 1, "later children should fire the handler")

	frame:Destroy()
end)

case("invalid children fail and leave valid instances detached", function()

	local holder = Instance.new('Folder')
	local attached = Instance.new('Frame')
	attached.Parent = holder

	local child = Instance.new('Frame')

	local scenarios: { { children: any, message: string } } = {
		{ children = { child, "text" }, message = "new children must be" },
		{ children = { named = child }, message = "new children must be" },
		{ children = { [0] = child }, message = "new children must be" },
		{ children = { [-1] = child }, message = "new children must be" },
		{ children = { [1.5] = child }, message = "new children must be" },
		{ children = { [math.huge] = child }, message = "new children must be" },
		{ children = function() return child end, message = "new children must be" },
		{ children = { child, child }, message = "more than once" },
		{ children = { child, attached }, message = "already has a Parent" },
	}

	for _,scenario in scenarios do

		local success, err = pcall(function() new 'Frame' { children = scenario.children } end)

		assert(not success, "new should fail")
		assert(string.find(tostring(err), scenario.message, 1, true), `unexpected error: {err}`)
		assert(child.Parent == nil, "the valid child should not be attached")
		assert(attached.Parent == holder, "the hierarchy should be unchanged")
	end

	child.Parent = holder
	holder:Destroy()
end)

case("children are released when the construction fails", function()

	local holder = Instance.new('Folder')
	local child = Instance.new('Frame')
	local expectedError = "Parent getter failed"

	local success, err = pcall(mount, nil:: any, function()

		new 'Frame' {
			children = child,
			Parent = function() error(expectedError, 0) end,
		}
	end)

	assert(not success, "new should fail")
	assert(tostring(err) == expectedError, "the original error should be preserved")
	assert(child.Parent == nil, "the child should be detached")

	local movable = pcall(function() child.Parent = holder end)
	assert(movable, "the child should not be destroyed")

	holder:Destroy()
end)

case("destroying a root stops the bindings of nested children", function()

	local text, setText = signal("First")
	local target = Instance.new('Folder')
	local runs = 0
	local label: Instance

	local root = mount(target, function()

		label = new 'TextLabel' {
			Text = function() runs += 1; return text() end,
		}

		return new 'Frame' {
			children = { new 'Frame' { children = label } },
		}
	end)

	setText("Second")

	assert((label:: TextLabel).Text == "Second", "the nested child should follow the signal")
	assert(runs == 2, "the binding should run once per change")

	root:destroy()
	setText("Third")

	assert(#target:GetChildren() == 0, "the tree should be removed")
	assert(label.Parent == nil, "the nested child should be removed")
	assert(runs == 2, "the binding should stop with the root")

	target:Destroy()
end)

case("children are destroyed with their parent", function()

	local external = Instance.new('Frame')
	local target = Instance.new('Folder')

	local root = mount(target, function()

		return new 'Frame' { children = external }
	end)

	root:destroy()

	local movable = pcall(function() external.Parent = target end)
	assert(not movable, "the child should be destroyed")

	target:Destroy()
end)

return cases