--!strict

local Ownership = require(`../core/internal/ownership`)
local Context = require(`../core/internal/context`)
local effect = require(`../core/effect`)

type Props = { [string]: unknown }

local function read(instance: any, property: string): unknown

	return instance[property]
end

local function apply(instance: any, property: string, value: unknown, owned: boolean): ()

	if type(value) ~= 'function' then instance[property] = value; return end

	-- Callback members such as OnInvoke cannot be read, so they receive the function itself
	if not pcall(read, instance, property) then instance[property] = value; return end

	if not owned then error(`new cannot bind {property} without an owner`, 0) end

	local getter = value:: () -> unknown
	effect(function() instance[property] = getter() end)
end

local function new(className: string): (Props) -> Instance
	return function(props: Props): Instance

		local instance = Instance.new(className)
		local writable = instance:: any
		local owned = Context.getOwner() ~= nil

		-- Owns the bindings of this instance so a failed construction can dispose them
		local owner = Ownership.create()

		local success, err = pcall(Ownership.run, owner, function()

			for property, value in props do

				if property == "Parent" then continue end

				apply(writable, property, value, owned)
			end

			local parent = props.Parent
			if parent == nil then return end

			apply(writable, "Parent", parent, owned)
		end)

		if not success then
			pcall(Ownership.dispose, owner)
			pcall(instance.Destroy, instance)
			error(err, 0)
		end

		Ownership.register(function()

			instance:Destroy()
		end)

		if #owner.disposables == 0 then return instance end

		-- Registered after the instance so bindings stop before it is destroyed
		Ownership.register(function()

			Ownership.dispose(owner)
		end)

		return instance
	end
end

return new