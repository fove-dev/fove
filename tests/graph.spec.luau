--!strict

local test = require(`@std/test`)

local Context = require(`../src/core/internal/context`)
local Graph = require(`../src/core/internal/graph`)
local Types = require(`../src/core/internal/types`)

type Source = Types.Source
type Observer = Types.Observer

test.case("graph tracks dependencies", function(asserts)

	local source: Source = {
		subscribers = {},
		positions = {},
		lastRun = 0,
		state = Graph.CLEAN,
	}

	local observer: Observer = {
		dependencies = {},
		slots = {},
		cursor = 0,
		run = 0,
		state = Graph.CLEAN,
		order = 0,
	}

	Graph.begin(observer)
	local previous = Context.setObserver(observer)

	Graph.track(source)

	Context.setObserver(previous)

	asserts.eq(source.subscribers[1], observer)
	asserts.eq(observer.dependencies[1], source)
end)

test.case("graph ignores reads without an active observer", function(asserts)

	local source: Source = {
		subscribers = {},
		positions = {},
		lastRun = 0,
		state = Graph.CLEAN,
	}

	local previous = Context.setObserver(nil)

	Graph.track(source)

	Context.setObserver(previous)

	local hasSubscriber = next(source.subscribers) ~= nil

	asserts.eq(hasSubscriber, false)
end)

test.case("graph does not duplicate dependencies", function(asserts)

	local source: Source = {
		subscribers = {},
		positions = {},
		lastRun = 0,
		state = Graph.CLEAN,
	}

	local observer: Observer = {
		dependencies = {},
		slots = {},
		cursor = 0,
		run = 0,
		state = Graph.CLEAN,
		order = 0,
	}

	Graph.begin(observer)
	local previous = Context.setObserver(observer)

	Graph.track(source)
	Graph.track(source)

	Context.setObserver(previous)

	local subscriberCount = 0; for _ in source.subscribers do subscriberCount += 1 end
	local dependencyCount = 0; for _ in observer.dependencies do dependencyCount += 1 end

	asserts.eq(1, subscriberCount)
	asserts.eq(1, dependencyCount)
end)