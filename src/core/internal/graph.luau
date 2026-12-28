--!strict

local Types = require(`./types`)
local Context = require(`./context`)
local Scheduler = require(`./scheduler`)

type Observer = Types.Observer
type Source = Types.Source

const CLEAN = 0
const FAILED = 1
const CHECK = 2
const DIRTY = 3
const CHECKING = 4
const EVALUATING = 5
const DISPOSED = 6

local getObserver = Context.getObserver
local enqueue = Scheduler.enqueue

local lastRun = 0

local Graph = {
	CLEAN = CLEAN,
	FAILED = FAILED, -- threw, and keeps its error until a dependency changes
	CHECK = CHECK, -- a computed dependency may have changed
	DIRTY = DIRTY,
	CHECKING = CHECKING,
	EVALUATING = EVALUATING,
	DISPOSED = DISPOSED,
}

local function trim(observer: Observer, first: number): ()

	local dependencies = observer.dependencies
	local slots = observer.slots

	for index = #dependencies, first, -1 do

		local source = dependencies[index]
		local subscribers = source.subscribers
		local positions = source.positions

		local slot = slots[index]
		local last = #subscribers

		if slot ~= last then
			local moved = subscribers[last]
			local position = positions[last]

			subscribers[slot] = moved
			positions[slot] = position
			moved.slots[position] = slot
		end

		subscribers[last] = nil
		positions[last] = nil
		dependencies[index] = nil
		slots[index] = nil
	end
end

-- Reading the same dependencies in the same order keeps the existing edges, which also keeps subscribers in creation order
function Graph.track(source: Source): ()

	local observer = getObserver()
	if observer == nil then return end

	local cursor = observer.cursor + 1
	local dependencies = observer.dependencies
	local current = dependencies[cursor]

	if current == source then
		observer.cursor = cursor
		source.lastRun = observer.run
		return
	end

	if source.lastRun == observer.run then return end
	if current ~= nil then trim(observer, cursor) end

	local slot = #source.subscribers + 1

	source.lastRun = observer.run
	source.subscribers[slot] = observer
	source.positions[slot] = cursor

	dependencies[cursor] = source
	observer.slots[cursor] = slot
	observer.cursor = cursor
end

local function notify(source: Source, state: number): ()

	local positions = source.positions

	for slot, observer in source.subscribers do

		-- Edges after the cursor belong to the previous run and were not read again yet
		if positions[slot] > observer.cursor then continue end

		local current = observer.state

		if current > FAILED then
			if current == CHECK then observer.state = state end

			if current == CHECKING then observer.state = DIRTY end

			continue
		end

		observer.state = state

		if observer.order > 0 then enqueue(observer:: any); continue end

		notify(observer:: any, CHECK)
	end
end

Graph.notify = notify

-- Subscribers waiting to know whether this source changed must run
function Graph.confirm(source: Source): ()

	for _,observer in source.subscribers do

		if observer.state ~= CHECK and observer.state ~= CHECKING then continue end

		observer.state = DIRTY
	end
end

function Graph.changed(observer: Observer): boolean

	local dependencies = observer.dependencies
	local index = 1

	while index <= #dependencies do

		local source = dependencies[index]
		index += 1

		local state = source.state
		if state <= FAILED then continue end
		if state > DIRTY then return true end

		local refresh = source.refresh
		if refresh then refresh(source) end

		if observer.state == CHECKING then continue end

		return true
	end

	return observer.state ~= CHECKING
end

function Graph.begin(observer: Observer): ()

	lastRun += 1

	observer.run = lastRun
	observer.cursor = 0
end

function Graph.finish(observer: Observer): ()

	local first = observer.cursor + 1
	if observer.dependencies[first] ~= nil then trim(observer, first) end
end

function Graph.detach(observer: Observer): ()

	trim(observer, 1)
	observer.cursor = 0
end

return Graph