--!strict

local Ownership = require(`../core/internal/ownership`)
local untrack = require(`../core/untrack`)

export type Root = {
	destroy: (self: Root) -> (),
}

export type Children = Instance | { Instance } | { Instance? }

const INVALID_RETURN = "mount callback must return an Instance, an array of Instances or nil"

local function capture(...: unknown): (number, unknown)

	return select('#', ...), (...)
end

local function collect(child: unknown, attached: { Instance }): ()

	if typeof(child) ~= 'Instance' then error(INVALID_RETURN, 0) end
	if child.Parent ~= nil then error(`mount cannot attach {child:GetFullName()} because it already has a Parent`, 0) end
	if table.find(attached, child) then error(`mount cannot attach {child:GetFullName()} more than once`, 0) end

	table.insert(attached, child)
end

local function attach(target: Instance, children: unknown, count: number, attached: { Instance }): ()

	if count > 1 then error(INVALID_RETURN, 0) end
	if children == nil then return end

	if type(children) == 'table' then
		for key, child in children do

			if type(key) ~= 'number' then error(INVALID_RETURN, 0) end

			collect(child, attached)
		end
	else
		collect(children, attached)
	end

	for _,instance in attached do

		instance.Parent = target
	end
end

local function detach(target: Instance, attached: { Instance }): ()

	for index = #attached, 1, -1 do

		local instance = attached[index]
		if instance.Parent ~= target then continue end

		instance.Parent = nil
	end

	table.clear(attached)
end

local function mount(target: Instance, callback: () -> ...Children?): Root

	local owner = Ownership.create()
	local attached: { Instance } = {}

	local children: unknown = nil
	local count = 0

	local root = {}:: Root

	function root:destroy(): ()

		Ownership.dispose(owner)
	end

	local success, err = pcall(Ownership.run, owner, function()

		-- Registered first so it runs last: owned instances are destroyed before external ones are detached
		Ownership.register(function()

			detach(target, attached)
		end)

		count, children = capture(untrack(callback))
	end)

	if success then success, err = pcall(attach, target, children, count, attached) end
	if success then return root end

	pcall(Ownership.dispose, owner)
	error(err, 0)
end

return mount