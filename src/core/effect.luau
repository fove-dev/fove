--!strict

local Ownership = require(`./internal/ownership`)
local Scheduler = require(`./internal/scheduler`)
local Context = require(`./internal/context`)
local Graph = require(`./internal/graph`)
local Types = require(`./internal/types`)

type EffectNode = Types.Observer & Types.Owner & Types.Job & {
	callback: () -> (),
}

const CLEAN = Graph.CLEAN
const CHECK = Graph.CHECK
const CHECKING = Graph.CHECKING

local begin = Graph.begin
local finish = Graph.finish
local changed = Graph.changed
local enter = Context.enter
local restore = Context.restore

local function run(node: EffectNode): (boolean, unknown)

	if node.disposables then
		node.cursor = 0 -- Edges from the previous run must not react to its cleanup

		local cleanupSuccess, cleanupErr = Ownership.clear(node)
		if not cleanupSuccess then
			node.disposed = true
			Graph.detach(node)
			return false, cleanupErr
		end

		if node.disposed then return true, nil end
	end

	begin(node)

	local previousObserver, previousOwner = enter(node)
	local success, err = pcall(node.callback)

	restore(previousObserver, previousOwner)

	if success and not node.disposed then finish(node) else Graph.detach(node) end
	if success then return true, nil end

	node.disposed = true
	Ownership.clear(node)

	return false, err
end

local function update(node: EffectNode, looping: boolean): (boolean, unknown)

	if node.disposed then return true, nil end

	if looping then
		node.state = CLEAN
		return false, "Fove: reactive update loop detected"
	end

	local unchanged = false

	if node.state == CHECK then
		node.state = CHECKING
		unchanged = not changed(node)
	end

	node.state = CLEAN

	if unchanged or node.disposed then return true, nil end

	return run(node)
end

local function effect(callback: () -> ()): () -> ()

	local node: EffectNode = {
		dependencies = {},
		slots = {},
		cursor = 0,
		run = 0,

		disposables = false,
		disposed = false,

		state = CLEAN,
		order = Scheduler.nextOrder(),
		flush = 0,
		runs = 0,
		callback = callback,
		update = update,
	}

	local function dispose(): ()
		if node.disposed then return end
		node.disposed = true

		Graph.detach(node)

		local success, err = Ownership.clear(node)
		if not success then error(err, 0) end
	end

	Ownership.register(dispose)
	Scheduler.beginBatch()

	local success, err = run(node)
	local flushSuccess, flushErr = Scheduler.endBatch()

	if success and flushSuccess then return dispose end

	pcall(dispose)
	error(if not success then err else flushErr, 0)
end

return effect