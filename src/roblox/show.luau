--!strict

local computed = require(`../core/computed`)
local effect = require(`../core/effect`)
local onCleanup = require(`../core/onCleanup`)
local Ownership = require(`../core/internal/ownership`)
local Children = require(`./internal/children`)
local mount = require(`./mount`)

type Component = () -> ...mount.Children?

local function show(condition: () -> unknown, component: Component, fallback: Component?): Children.Dynamic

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

			local visible = computed(function() return if condition() then true else false end)

			effect(function()

				disposeOnError(function()
					local content = if visible() then component else fallback
					if content == nil then return end

					local root = mount(target, content)

					-- The effect runs this before its callback, so the callback cannot catch its errors
					onCleanup(function()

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