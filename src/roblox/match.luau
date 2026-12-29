--!strict

local Children = require(`./internal/children`)
local swap = require(`./internal/swap`)

type Content = swap.Content

local function match<K>(value: () -> K?, cases: { read [K]: Content }, fallback: Content?): Children.Dynamic

	if type(value) ~= 'function' then error("match value must be a function, such as a signal getter", 2) end
	if type(cases) ~= 'table' then error("match cases must be a table of components", 2) end

	local function attach(target: Instance): ()

		-- Every value without a case becomes nil, so a change between them keeps the fallback
		local function selectCase(): K?
			local key = value()

			return if key ~= nil and cases[key] then key else nil
		end

		swap(target, selectCase, function(selected)

			return function(): Content?
				local key = selected()
				if key == nil then return fallback end

				return cases[key]
			end
		end)
	end

	return { attach = attach }
end

return match