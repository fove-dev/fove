--!strict

local Ownership = require(`../core/internal/ownership`)
local Context = require(`../core/internal/context`)
local effect = require(`../core/effect`)
local Children = require(`./internal/children`)

type Props = { [string]: unknown, children: Children.Children? }
type Handler = (...any) -> ()

const INVALID_CHILDREN = "new children must be an Instance, an array of Instances or nil"

local function read(instance: any, property: string): unknown

	return instance[property]
end

-- An event can fire in the middle of an effect, which must not track what the handler reads or own what it creates
local function isolate(handler: Handler): Handler
	return function(...: any): ()
		local observer = Context.setObserver(nil)
		local owner = Context.setOwner(nil)
		if observer == nil and owner == nil then handler(...); return end

		-- Returns as soon as the handler yields, so the effect never continues without its context
		task.spawn(handler, ...)
		Context.restore(observer, owner)
	end
end

local function apply(instance: any, property: string, value: unknown, owned: boolean): Handler?

	if type(value) ~= 'function' then instance[property] = value; return nil end

	local readable, current = pcall(read, instance, property)

	-- Callback members such as OnInvoke cannot be read, so they receive the function itself
	if not readable then instance[property] = value; return nil end
	if typeof(current) == 'RBXScriptSignal' then return value:: Handler end

	if not owned then error(`new cannot bind {property} without an owner`, 0) end

	local getter = value:: () -> unknown
	effect(function() instance[property] = getter() end)

	return nil
end

local function new(className: string): (Props) -> Instance
	return function(props: Props): Instance

		local instance = Instance.new(className)
		local writable = instance:: any
		local owned = Context.getOwner() ~= nil

		local children = props.children
		local attached: { Instance }? = nil

		local owner = Ownership.create()

		local success, err = pcall(Ownership.run, owner, function()
			local events: { [string]: Handler }? = nil

			for property, value in props do

				if property == 'Parent' or property == "children" then continue end

				local handler = apply(writable, property, value, owned)
				if handler == nil then continue end

				events = events or {}
				events[property] = handler
			end

			if children ~= nil then
				attached = {}
				Children.attach(instance, children, attached, "new", INVALID_CHILDREN, owned)
			end

			-- Connected after the other properties, so applying them does not fire the handlers
			if events then
				for event, handler in events do writable[event]:Connect(isolate(handler)) end
			end

			local parent = props.Parent
			if parent == nil then return end

			apply(writable, 'Parent', parent, owned)
		end)

		if not success then
			pcall(Ownership.dispose, owner)
			if attached then pcall(Children.detach, instance, attached) end
			pcall(instance.Destroy, instance)
			error(err, 0)
		end

		Ownership.register(function()

			instance:Destroy()
		end)

		if not owner.disposables then return instance end

		-- Registered after the instance so bindings stop before it is destroyed
		Ownership.register(function()

			Ownership.dispose(owner)
		end)

		return instance
	end
end

return new