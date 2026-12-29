--!strict

local computed = require(`../core/computed`)
local signal = require(`../core/signal`)
local effect = require(`../core/effect`)
local untrack = require(`../core/untrack`)
local onCleanup = require(`../core/onCleanup`)
local Ownership = require(`../core/internal/ownership`)
local Children = require(`./internal/children`)
local mount = require(`./mount`)

type Component<T> = (item: () -> T) -> ...mount.Children?
type Content = () -> ...mount.Children?

local function show<T>(condition: () -> (T | false)?, component: Component<T> | Content, fallback: Content?): Children.Dynamic

	if type(condition) ~= 'function' then error("show condition must be a function, such as a signal getter", 2) end

	local function attach(target: Instance): ()
		local owner = Ownership.create()

		local function disposeOnError(callback: () -> ()): ()
			local success, err = pcall(callback)
			if success then return end

			pcall(Ownership.dispose, owner)
			error(err, 0)
		end

		Ownership.register(function()

			Ownership.dispose(owner)
		end)

		Ownership.run(owner, function()

			local value = computed(condition)
			local visible = computed(function() return if value() then true else false end)

			local function getContent(): (Content?, (() -> ())?)
				if not visible() then return fallback, nil end

				-- A tracked read would create the component again for every new value
				local item, setItem = signal(untrack(value):: T)

				-- Created before the component, so the effects inside it only run with the new value
				local stopUpdates = effect(function() setItem(value():: T) end)

				return function() return (component:: Component<T>)(item) end, stopUpdates
			end

			effect(function()

				disposeOnError(function()
					local content, stopUpdates = getContent()
					if content == nil then return end

					local root = mount(target, content)

					-- The effect runs this before its callback, so the callback cannot catch its errors
					onCleanup(function()

						-- A component cleanup can change the condition, which must not reach the getter
						if stopUpdates then stopUpdates() end

						disposeOnError(function() root:destroy() end)
					end)
				end)
			end)
		end)

		return
	end

	return { attach = attach }
end

return show