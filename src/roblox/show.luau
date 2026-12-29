--!strict

local computed = require(`../core/computed`)
local signal = require(`../core/signal`)
local effect = require(`../core/effect`)
local untrack = require(`../core/untrack`)
local Children = require(`./internal/children`)
local swap = require(`./internal/swap`)
local mount = require(`./mount`)

type Component<T> = (item: () -> T) -> ...mount.Children?
type Content = swap.Content

local function show<T>(condition: () -> (T | false)?, component: Component<T> | Content, fallback: Content?): Children.Dynamic

	if type(condition) ~= 'function' then error("show condition must be a function, such as a signal getter", 2) end

	local function attach(target: Instance): ()

		swap(target, condition, function(value)

			local visible = computed(function() return if value() then true else false end)

			return function(): Content?
				if not visible() then return fallback end

				-- A tracked read would create the component again for every new value
				local item, setItem = signal(untrack(value):: T)

				-- Created before the component, so the effects inside it only run with the new value
				effect(function() setItem(value():: T) end)

				return function() return (component:: Component<T>)(item) end
			end
		end)
	end

	return { attach = attach }
end

return show