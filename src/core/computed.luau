--!strict

local Ownership = require(`./internal/ownership`)
local Context = require(`./internal/context`)
local Graph = require(`./internal/graph`)
local Types = require(`./internal/types`)

type ComputedNode = Types.Source & Types.Observer & Types.Owner & {
	value: any,
	err: unknown,
	callback: () -> any,
}

const CLEAN = Graph.CLEAN
const FAILED = Graph.FAILED
const CHECK = Graph.CHECK
const DIRTY = Graph.DIRTY
const CHECKING = Graph.CHECKING
const EVALUATING = Graph.EVALUATING
const DISPOSED = Graph.DISPOSED

local track = Graph.track
local begin = Graph.begin
local finish = Graph.finish
local changed = Graph.changed
local confirm = Graph.confirm
local enter = Context.enter
local restore = Context.restore

-- Never equal to a calculated value, so the first success always counts as a change
const NO_VALUE = table.freeze({})

local function fail(node: ComputedNode, err: unknown): (boolean, unknown)

	node.value = NO_VALUE
	node.err = err

	if not node.disposed then node.state = FAILED end

	confirm(node)

	return false, err
end

local function evaluate(node: ComputedNode): (boolean, unknown)

	node.state = EVALUATING

	if node.disposables then
		local success, err = Ownership.clear(node)
		if not success then return fail(node, err) end
	end

	begin(node)

	local previousObserver, previousOwner = enter(node)
	local success, result = pcall(node.callback)

	restore(previousObserver, previousOwner)

	if node.disposed then Graph.detach(node) else finish(node) end
	if not success then return fail(node, result) end

	if not node.disposed then node.state = CLEAN end
	if node.value == result then return true, nil end

	node.value = result
	confirm(node)

	return true, nil
end

local function refresh(node: ComputedNode): (boolean, unknown)

	if node.state == CHECK then
		node.state = CHECKING

		if not changed(node) then node.state = if node.value == NO_VALUE then FAILED else CLEAN end

		-- A read during the check may have already recalculated or disposed it
		if node.state == CLEAN or node.state == DISPOSED then return true, nil end
		if node.state == FAILED then return false, node.err end
	end

	return evaluate(node)
end

local function computed<T>(callback: () -> T): () -> T

	local node: ComputedNode = {
		subscribers = {},
		positions = {},
		lastRun = 0,

		dependencies = {},
		slots = {},
		cursor = 0,
		run = 0,
		order = 0,

		disposables = false,
		disposed = false,

		state = DIRTY,
		value = NO_VALUE,
		err = nil:: unknown,
		callback = callback,
		refresh = refresh,
	}

	Ownership.register(function()

		if node.disposed then return end
		node.disposed = true
		node.state = DISPOSED

		Graph.detach(node)

		local success, err = Ownership.clear(node)
		if not success then error(err, 0) end
	end)

	local function get(): T

		local state = node.state

		if state == DISPOSED then error("cannot read a disposed computed", 2) end

		-- Tracked before failing, so a computed inside a cycle is notified when the cycle disappears
		track(node)
		if state == EVALUATING then error("circular computed dependency detected", 2) end
		if state == CLEAN then return node.value end

		-- The error stays cached until a dependency changes. Without dependencies nothing would clear it
		if state == FAILED and #node.dependencies > 0 then error(node.err, 0) end

		local success, err = refresh(node)
		if not success then error(err, 0) end

		return node.value
	end

	return get
end

return computed