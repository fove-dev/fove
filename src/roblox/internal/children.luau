--!strict

export type Dynamic = { attach: (target: Instance) -> () }
export type Child = Instance | Dynamic
export type Children = Child | { read [number]: Child? }

local Children = {}

local function isDynamic(child: any): boolean

	return type(child) == 'table' and type(child.attach) == 'function'
end

local function assertDetached(child: Instance, source: string): ()

	if child.Parent ~= nil then error(`{source} cannot attach {child:GetFullName()} because it already has a Parent`, 0) end
end

local function collect(child: unknown, validated: { Child }, source: string, invalid: string, owned: boolean): ()

	if isDynamic(child) then
		if not owned then error(`{source} cannot attach dynamic children without an owner`, 0) end

		table.insert(validated, child:: Dynamic)

		return
	end

	if typeof(child) ~= 'Instance' then error(invalid, 0) end
	assertDetached(child, source)

	if table.find(validated, child) then error(`{source} cannot attach {child:GetFullName()} more than once`, 0) end

	table.insert(validated, child)
end

local function sort(validated: { Child }, children: { [number]: Child }): ()

	local indexes = {}
	for index in children do table.insert(indexes, index) end

	table.sort(indexes)

	for position, index in indexes do validated[position] = children[index] end
end

function Children.attach(target: Instance, children: unknown, attached: { Instance }, source: string, invalid: string, owned: boolean): ()

	if children == nil then return end

	local validated: { Child } = {}

	if type(children) == 'table' and not isDynamic(children) then
		local previous = 0
		local ordered = true

		for index, child in children do

			if type(index) ~= 'number' or index < 1 or index % 1 ~= 0 then error(invalid, 0) end
			if index < previous then ordered = false end

			previous = index
			collect(child, validated, source, invalid, owned)
		end

		-- Lists with large gaps are not iterated in index order
		if not ordered then sort(validated, children:: any) end
	else
		collect(children, validated, source, invalid, owned)
	end

	for _,child in validated do

		if typeof(child) ~= 'Instance' then child.attach(target); continue end

		-- A show earlier in the list may have attached this instance after it was validated
		assertDetached(child, source)
		child.Parent = target
		table.insert(attached, child)
	end
end

function Children.detach(target: Instance, attached: { Instance }): ()

	for index = #attached, 1, -1 do

		local child = attached[index]
		if child.Parent ~= target then continue end

		child.Parent = nil
	end

	table.clear(attached)
end

return Children