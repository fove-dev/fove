--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage')
local Fove = require(ReplicatedStorage.Modules.Fove)

local mount = Fove.mount
local new = Fove.new

type Case = { name: string, run: () -> () }

local cases: { Case } = {}

local function case(name: string, run: () -> ()): ()

	table.insert(cases, { name = name, run = run })
end

local function createTarget(): (Instance, Instance)

	local container = Instance.new('Folder')
	local target = Instance.new('Folder')

	target.Parent = container

	return container, target
end

-- Destroyed instances have a locked Parent. Only call after other Parent assertions: it resets Parent to nil
local function isDestroyed(instance: Instance): boolean

	local probe = Instance.new('Folder')
	local success = pcall(function()

		instance.Parent = probe
	end)

	if success then instance.Parent = nil end
	probe:Destroy()

	return not success
end

case("mount attaches a single returned instance to the target", function()

	local container, target = createTarget()
	local root = mount(target, function()

		return new 'Frame' {}
	end)

	local children = target:GetChildren()
	assert(#children == 1 and children[1].ClassName == 'Frame', "frame should be attached to the target")

	root:destroy()
	container:Destroy()
end)

case("mount attaches multiple returned instances in order", function()

	local container, target = createTarget()
	local root = mount(target, function()
		return {
			new 'Frame' {},
			new 'TextLabel' {},
		}
	end)

	local children = target:GetChildren()
	assert(#children == 2, "both instances should be attached")
	assert(children[1].ClassName == 'Frame' and children[2].ClassName == 'TextLabel', "instances should keep their order")

	root:destroy()
	assert(#target:GetChildren() == 0, "destroy should remove every owned instance")

	container:Destroy()
end)

case("mount without a return value attaches nothing", function()

	local container, target = createTarget()
	local root = mount(target, function() end)

	assert(#target:GetChildren() == 0, "nothing should be attached")

	root:destroy()
	container:Destroy()
end)

case("instances are not parented while the callback runs", function()

	local container, target = createTarget()
	local root = mount(target, function()

		local frame = new 'Frame' {}
		local label = new 'TextLabel' {}

		assert(frame.Parent == nil and label.Parent == nil, "new must not parent implicitly")
		assert(#target:GetChildren() == 0, "the target must stay empty until the callback completes")

		return { frame, label }
	end)

	assert(#target:GetChildren() == 2, "instances should be attached after the callback")

	root:destroy()
	container:Destroy()
end)

case("destroying a root destroys owned instances and preserves the target", function()

	local container, target = createTarget()
	local root = mount(target, function()

		return new 'Frame' {}
	end)

	local frame = target:GetChildren()[1]

	root:destroy()

	assert(#target:GetChildren() == 0, "the target should be empty")
	assert(target.Parent == container, "the target must not be destroyed")
	assert(isDestroyed(frame), "owned instances should be destroyed")

	container:Destroy()
end)

case("destroying a root remains idempotent", function()

	local container, target = createTarget()
	local root = mount(target, function()

		return new 'Frame' {}
	end)

	root:destroy()
	root:destroy()
	root:destroy()

	assert(#target:GetChildren() == 0, "the target should be empty")
	assert(target.Parent == container, "the target must not be destroyed")

	container:Destroy()
end)

case("multiple roots on the same target remain independent", function()

	local container, target = createTarget()
	local first = mount(target, function()

		return new 'Frame' { Name = "First" }
	end)

	local second = mount(target, function()

		return new 'Frame' { Name = "Second" }
	end)

	first:destroy()

	assert(target:FindFirstChild("First") == nil, "the first root should be removed")
	assert(target:FindFirstChild("Second") ~= nil, "the second root should remain")

	second:destroy()

	assert(#target:GetChildren() == 0, "the target should be empty")

	container:Destroy()
end)

case("explicit Parent is respected and owned by the root", function()

	local container, target = createTarget()
	local holder = Instance.new('Folder')
	local root = mount(target, function()

		new 'Frame' { Parent = holder }
	end)

	assert(#holder:GetChildren() == 1, "explicit Parent should be applied")
	assert(#target:GetChildren() == 0, "explicitly parented instances should not be attached to the target")

	root:destroy()

	assert(#holder:GetChildren() == 0, "explicitly parented instances are still owned by the root")

	holder:Destroy()
	container:Destroy()
end)

case("returning an instance that already has a Parent fails and rolls back", function()

	local container, target = createTarget()
	local holder = Instance.new('Folder')

	local success, err = pcall(mount, target, function()

		return {
			new 'Frame' {},
			new 'Frame' { Parent = holder },
		}
	end)

	assert(not success, "mount should fail")
	assert(string.find(tostring(err), "already has a Parent", 1, true) ~= nil, "error should explain the conflict")
	assert(#target:GetChildren() == 0, "nothing should be attached")
	assert(#holder:GetChildren() == 0, "owned instances should be destroyed")

	holder:Destroy()
	container:Destroy()
end)

case("callback failures roll back created instances", function()

	local container, target = createTarget()
	local holder = Instance.new('Folder')

	local success, err = pcall(mount, target, function(): ()

		new 'Frame' { Parent = holder }
		error("mount failed")
	end)

	assert(not success, "mount should fail")
	assert(string.find(tostring(err), "mount failed", 1, true) ~= nil, "the original error should be preserved")
	assert(#holder:GetChildren() == 0, "created instances should be destroyed")
	assert(target.Parent == container, "the target must not be destroyed")

	holder:Destroy()
	container:Destroy()
end)

case("parenting failures roll back attached instances", function()

	local container, target = createTarget()
	local external = Instance.new('Folder')

	-- The container is an ancestor of the target, so attaching it fails natively
	local success = pcall(mount, target, function()
		return {
			new 'Frame' {},
			external,
			container,
		}
	end)

	assert(not success, "mount should fail")
	assert(#target:GetChildren() == 0, "attached instances should be rolled back")
	assert(target.Parent == container and container.Parent == nil, "the hierarchy should be unchanged")
	assert(external.Parent == nil, "external instances should be detached")
	assert(not isDestroyed(external), "external instances must not be destroyed")

	external:Destroy()
	container:Destroy()
end)

case("parenting failures preserve the original error when rollback fails", function()

	local container, target = createTarget()

	local success, err = pcall(mount, target, function()
		Fove.onCleanup(function() error("cleanup failed") end)

		return container
	end)

	assert(not success, "mount should fail")
	assert(string.find(tostring(err), "cleanup failed", 1, true) == nil, "the parenting error should be preserved")

	container:Destroy()
end)

case("external instances are attached and detached but never destroyed", function()

	local container, target = createTarget()
	local external = Instance.new('Frame')

	local root = mount(target, function() return external end)

	assert(external.Parent == target, "external instances should be attached")

	root:destroy()

	assert(external.Parent == nil, "external instances should be detached")
	assert(not isDestroyed(external), "external instances must not be destroyed")

	external:Destroy()
	container:Destroy()
end)

case("external instances moved after mounting are left in place", function()

	local container, target = createTarget()
	local external = Instance.new('Frame')
	local elsewhere = Instance.new('Folder')

	local root = mount(target, function() return external end)

	external.Parent = elsewhere

	root:destroy()

	assert(external.Parent == elsewhere, "moved external instances should not be detached")

	elsewhere:Destroy()
	container:Destroy()
end)

case("nil entries are skipped and the order is preserved", function()

	local container, target = createTarget()
	local visible = false

	local root = mount(target, function()

		return {
			new 'Frame' {},
			if visible then new 'ImageLabel' {} else nil,
			new 'TextLabel' {},
			if visible then new 'ImageLabel' {} else nil,
		}
	end)

	local children = target:GetChildren()
	assert(#children == 2, "nil entries should be skipped")
	assert(children[1].ClassName == 'Frame' and children[2].ClassName == 'TextLabel', "instances should keep their order")

	root:destroy()
	container:Destroy()
end)

case("returning a dictionary fails and rolls back", function()

	local container, target = createTarget()
	local frame: Instance

	local success, err = pcall(mount, target, function()
		frame = new 'Frame' {}

		return { title = frame }:: any
	end)

	assert(not success, "mount should fail")
	assert(string.find(tostring(err), "an array of Instances", 1, true) ~= nil, "the error should explain the expected value")
	assert(#target:GetChildren() == 0, "nothing should be attached")
	assert(isDestroyed(frame), "owned instances should be destroyed")

	container:Destroy()
end)

case("returning the same instance twice fails and rolls back", function()

	local container, target = createTarget()
	local frame: Instance

	local success, err = pcall(mount, target, function()
		frame = new 'Frame' {}

		return { frame, new 'TextLabel' {}, frame }
	end)

	assert(not success, "mount should fail")
	assert(string.find(tostring(err), "more than once", 1, true) ~= nil, "the error should explain the conflict")
	assert(#target:GetChildren() == 0, "nothing should be attached")
	assert(isDestroyed(frame), "owned instances should be destroyed")

	container:Destroy()
end)

return cases