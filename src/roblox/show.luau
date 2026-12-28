--!strict

local computed = require(`../core/computed`)
local effect = require(`../core/effect`)
local onCleanup = require(`../core/onCleanup`)
local Children = require(`./internal/children`)
local mount = require(`./mount`)

type Component = () -> ...mount.Children?

local function show(condition: () -> unknown, component: Component, fallback: Component?): Children.Dynamic

	if type(condition) ~= 'function' then error("show condition must be a function, such as a signal getter", 2) end

	local function attach(target: Instance): ()
		local visible = computed(function() return if condition() then true else false end)

		effect(function()
			local content = if visible() then component else fallback
			if content == nil then return end

			local root = mount(target, content)
			onCleanup(function() root:destroy() end)
		end)

		return
	end

	return { attach = attach }
end

return show