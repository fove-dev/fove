--!strict

local Scheduler = require(`./internal/scheduler`)
local Graph = require(`./internal/graph`)
local Types = require(`./internal/types`)

type SignalNode<T> = Types.Source & { value: T }

const DIRTY = Graph.DIRTY

local track = Graph.track
local notify = Graph.notify
local flush = Scheduler.flush

local function signal<T>(initialValue: T): (()->T, (T)->())

	local source: SignalNode<T> = {
		subscribers = {},
		positions = {},
		lastRun = 0,
		state = Graph.CLEAN,
		value = initialValue,
	}

	local function get(): T
		track(source)

		return source.value
	end

	local function set(newValue: T): ()
		if source.value == newValue then return end
		source.value = newValue

		notify(source, DIRTY)

		local success, err = flush()
		if not success then error(err, 0) end
	end

	return get, set
end

return signal