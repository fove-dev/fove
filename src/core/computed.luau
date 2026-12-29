--!strict

local Ownership = require(`./internal/ownership`)
local Context = require(`./internal/context`)
local Graph = require(`./internal/graph`)
local Types = require(`./internal/types`)

type ComputedNode = Types.Source & Types.Observer & Types.Owner & {
	value: any,
	err: unknown,
	checking: boolean,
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

-- A computed can return nil, so nil cannot mean "no value"
const NO_VALUE = table.freeze({})
const DISPOSED_READ = "cannot read a disposed computed"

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
		if node.disposed then return fail(node, DISPOSED_READ) end
	end

	begin(node)

	local previousObserver, previousOwner = enter(node)
	local success, result = pcall(node.callback)

	restore(previousObserver, previousOwner)

	-- A failure that read nothing keeps the previous dependencies, so a change can still recover it
	if not success and node.cursor == 0 then node.cursor = #node.dependencies end

	if node.disposed then Graph.detach(node) else finish(node) end
	if not success then return fail(node, result) end
	if node.disposed then return fail(node, DISPOSED_READ) end

	node.state = CLEAN

	if node.value == result then return true, nil end

	node.value = result
	confirm(node)

	return true, nil
end

local function refresh(node: ComputedNode): (boolean, unknown)

	if node.state == CHECK then
		node.state = CHECKING

		-- Kept apart from the state, which a cleanup can change to DIRTY while this check is still running
		local previousChecking = node.checking
		node.checking = true

		local hasChanged = changed(node)
		node.checking = previousChecking

		if not hasChanged then node.state = if node.value == NO_VALUE then FAILED else CLEAN end

		-- A read during the check may have already recalculated it
		if node.state == CLEAN then return true, nil end
		if node.state == FAILED then return false, node.err end

		if node.state == DISPOSED then return fail(node, node.err) end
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
		checking = false,
		callback = callback,
		refresh = refresh,
	}

	Ownership.register(function()

		if node.disposed then return end
		node.disposed = true
		node.state = DISPOSED
		node.err = DISPOSED_READ

		Graph.detach(node)

		local success, err = Ownership.clear(node)
		if success then return end

		-- The read waiting for the check would otherwise only report the disposal
		if node.checking then node.err = err end

		error(err, 0)
	end)

	local function get(): T

		local state = node.state
		if state == DISPOSED then
			local err = node.err
			if err == DISPOSED_READ then error(DISPOSED_READ, 2) end

			-- It failed while a reader was being checked, so this is the first read that can report the error
			node.err = DISPOSED_READ
			track(node)

			error(err, 0)
		end

		-- Tracked before failing, so a computed inside a cycle is notified when the cycle disappears
		track(node)
		if state == EVALUATING then error("circular computed dependency detected", 2) end
		if state == CLEAN then return node.value end

		-- Retry on read when no dependency can invalidate the error
		if state == FAILED and #node.dependencies > 0 then error(node.err, 0) end

		local success, err = refresh(node)
		if success then return node.value end
		if node.disposed then node.err = DISPOSED_READ end

		error(err, 0)
	end

	return get
end

return computed