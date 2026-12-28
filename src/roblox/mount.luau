--!strict

local Ownership = require(`../core/internal/ownership`)
local untrack = require(`../core/untrack`)
local Children = require(`./internal/children`)

export type Root = {
	destroy: (self: Root) -> (),
}

export type Children = Children.Children

const INVALID_RETURN = "mount callback must return an Instance, an array of Instances or nil"

local function capture(...: unknown): (number, unknown)

	return select('#', ...), (...)
end

local function mount(target: Instance, callback: () -> ...Children?): Root

	local owner = Ownership.create()
	local attached: { Instance } = {}

	local children: unknown = nil

	local root = {}:: Root

	function root:destroy(): ()

		Ownership.dispose(owner)
	end

	local success, err = pcall(Ownership.run, owner, function()

		-- Registered first so it runs last: owned instances are destroyed before external ones are detached
		Ownership.register(function()

			Children.detach(target, attached)
		end)

		local count, result = capture(untrack(callback))
		if count > 1 then error(INVALID_RETURN, 0) end

		children = result
	end)

	if success then success, err = pcall(Children.attach, target, children, attached, "mount", INVALID_RETURN) end
	if success then return root end

	pcall(Ownership.dispose, owner)
	error(err, 0)
end

return mount