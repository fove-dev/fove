--!strict

local computed = require(`../../core/computed`)
local effect = require(`../../core/effect`)
local untrack = require(`../../core/untrack`)
local Ownership = require(`../../core/internal/ownership`)
local mount = require(`../mount`)

export type Content = () -> ...mount.Children?
type GetContent = () -> Content?

local function swap<T>(target: Instance, source: () -> T, prepare: (value: () -> T) -> GetContent): ()

	local owner = Ownership.create()
	local root: mount.Root? = nil

	local function destroyContent(): ()

		if root then root:destroy() end
	end

	local function update(value: () -> T, getContent: GetContent): ()

		-- The cleanups of the content could hide or replace an error from the source, so it is read first.
		-- They can also change the source, and a tracked read would create the new content twice
		untrack(value)

		destroyContent()
		if owner.disposed then return end

		local content = getContent()
		if content == nil then return end

		local created = mount(target, content)

		-- The component may have destroyed the root that owns this content
		if owner.disposed then created:destroy(); return end

		root = created
	end

	Ownership.register(function()

		Ownership.dispose(owner)
	end)

	Ownership.run(owner, function()

		local value = computed(source)
		local getContent = prepare(value)

		-- Registered before the effect, so the effect stops before the content is destroyed
		Ownership.register(destroyContent)

		effect(function()
			local success, err = pcall(update, value, getContent)
			if success then return end

			pcall(Ownership.dispose, owner)
			error(err, 0)
		end)
	end)
end

return swap