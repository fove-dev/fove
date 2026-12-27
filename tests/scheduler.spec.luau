--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local effect = Fove.effect
local signal = Fove.signal
local batch = Fove.batch

test.case("scheduler deduplicates queued effects", function(asserts)

	local a, setA = signal(0)
	local b, setB = signal(0)

	local runs = 0

	effect(function() a(); b(); runs += 1 end)

	asserts.eq(runs, 1)

	setA(1)
	setB(1)

	asserts.eq(runs, 3)
end)

test.case("scheduler recovers after effect errors", function(asserts)

	local first, setFirst = signal(0)
	local second, setSecond = signal(0)

	local secondRuns = 0

	effect(function() if first() ~= 1 then return end; error("oops") end)
	effect(function() second(); secondRuns += 1 end)

	local success = pcall(function() setFirst(1) end)

	asserts.eq(success, false)

	setSecond(1)

	asserts.eq(secondRuns, 2)
end)

test.case("scheduler continues after callback errors", function(asserts)

	local Scheduler = require(`../src/core/internal/scheduler`)
	local order = {}

	local function job(update: () -> (boolean, unknown))

		return { order = Scheduler.nextOrder(), flush = 0, runs = 0, update = update }
	end

	Scheduler.beginBatch()
	Scheduler.enqueue(job(function() table.insert(order, "first"); return true, nil end))
	Scheduler.enqueue(job(function() table.insert(order, "failing"); return false, "oops" end))
	Scheduler.enqueue(job(function() table.insert(order, "last"); return true, nil end))

	local success = Scheduler.endBatch()

	asserts.eq(success, false)
	asserts.eq(#order, 3)
	asserts.eq(order[1], "first")
	asserts.eq(order[2], "failing")
	asserts.eq(order[3], "last")

	local recovered = false
	Scheduler.enqueue(job(function() recovered = true; return true, nil end))
	Scheduler.flush()

	asserts.eq(recovered, true)
end)

test.case("scheduler detects infinite reactive updates", function(asserts)

	local count, setCount = signal(0)
	local runs = 0

	local success, err = pcall(function()
		effect(function()
			local current = count()

			runs += 1

			if runs > 2000 then error("test safety limit reached") end

			setCount(current + 1)
		end)
	end)

	asserts.eq(success, false)
	asserts.eq(string.find(tostring(err), "reactive update loop", 1, true) ~= nil, true)

	local other, setOther = signal(0)
	local otherRuns = 0

	effect(function() other(); otherRuns += 1 end)

	setOther(1)

	asserts.eq(otherRuns, 2)
	asserts.eq(runs < 2000, true)
end)

test.case("scheduler allows finite reactive updates", function(asserts)

	local count, setCount = signal(0)
	local runs = 0

	effect(function()
		local current = count()

		runs += 1

		if current >= 5 then return end

		setCount(current + 1)
	end)

	asserts.eq(count(), 5)
	asserts.eq(runs, 6)
end)

test.case("scheduler runs effects in creation order", function(asserts)

	local value, setValue = signal(0)
	local order = {}

	for index = 1, 20 do

		effect(function() value(); table.insert(order, index) end)
	end

	table.clear(order)
	setValue(1)

	asserts.eq(#order, 20)

	for index = 1, 20 do

		asserts.eq(order[index], index)
	end
end)

test.case("effects queued during a flush keep creation order", function(asserts)

	local source, setSource = signal(0)
	local derived, setDerived = signal(0)
	local other, setOther = signal(0)

	local order = {}

	effect(function() derived(); table.insert(order, "first") end)
	effect(function() setDerived(source()); table.insert(order, "second") end)
	effect(function() other(); table.insert(order, "third") end)

	table.clear(order)

	batch(function()
		setSource(1)

		setOther(1)
	end)

	asserts.eq(table.concat(order, ","), "second,first,third")
end)