--!strict

export type Children = Instance | { Instance } | { Instance? }

local Children = {}

local function collect(child: unknown, attached: { Instance }, source: string, invalid: string): ()

	if typeof(child) ~= 'Instance' then error(invalid, 0) end
	if child.Parent ~= nil then error(`{source} cannot attach {child:GetFullName()} because it already has a Parent`, 0) end
	if table.find(attached, child) then error(`{source} cannot attach {child:GetFullName()} more than once`, 0) end

	table.insert(attached, child)
end

local function sort(attached: { Instance }, children: { [number]: Instance }): ()

	local indexes: { [Instance]: number } = {}
	for index, child in children do indexes[child] = index end

	table.sort(attached, function(a, b) return indexes[a] < indexes[b] end)
end

function Children.attach(target: Instance, children: unknown, attached: { Instance }, source: string, invalid: string): ()

	if children == nil then return end

	if type(children) == 'table' then
		local previous = 0
		local ordered = true

		for index, child in children do

			if type(index) ~= 'number' or index < 1 or index % 1 ~= 0 then error(invalid, 0) end
			if index < previous then ordered = false end

			previous = index
			collect(child, attached, source, invalid)
		end

		-- Lists with large gaps are not iterated in index order
		if not ordered then sort(attached, children:: any) end
	else
		collect(children, attached, source, invalid)
	end

	for _,instance in attached do

		instance.Parent = target
	end
end

function Children.detach(target: Instance, attached: { Instance }): ()

	for index = #attached, 1, -1 do

		local instance = attached[index]
		if instance.Parent ~= target then continue end

		instance.Parent = nil
	end

	table.clear(attached)
end

return Children