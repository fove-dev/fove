--!strict

local test = require(`@std/test`)

local Fove = require(`../src`)
local Ownership = require(`../src/core/internal/ownership`)

local signal = Fove.signal
local computed = Fove.computed

test.case("ownership disposes callbacks in reverse order", function(asserts)

	local owner = Ownership.create()
	local order = {}

	Ownership.run(owner, function()

		Ownership.register(function() table.insert(order, "first") end)
		Ownership.register(function() table.insert(order, "second") end)
		Ownership.register(function() table.insert(order, "third") end)
	end)

	Ownership.dispose(owner)

	asserts.eq(order[1], "third")
	asserts.eq(order[2], "second")
	asserts.eq(order[3], "first")
end)

test.case("ownership dispose remains idempotent", function(asserts)

	local owner = Ownership.create()
	local runs = 0

	Ownership.run(owner, function()

		Ownership.register(function() runs += 1 end)
	end)

	Ownership.dispose(owner)
	Ownership.dispose(owner)

	asserts.eq(runs, 1)
end)

test.case("owned computed values cannot be reused after disposal", function(asserts)

	local owner = Ownership.create()
	local source, setSource = signal(1)

	local runs = 0
	local derived: (() -> number)? = nil

	Ownership.run(owner, function()
		derived = computed(function() runs += 1; return source()*2 end)

		asserts.eq((derived:: () -> number)(), 2)
	end)

	asserts.eq(runs, 1)

	Ownership.dispose(owner)

	setSource(2)

	local success = pcall(function() (derived:: () -> number)() end)

	asserts.eq(success, false)
	asserts.eq(runs, 1)
end)

test.case("ownership completes cleanup after errors", function(asserts)

	local owner = Ownership.create()
	local order = {}

	Ownership.run(owner, function()

		Ownership.register(function() table.insert(order, "first") end)
		Ownership.register(function() table.insert(order, "failing"); error("cleanup failed") end)
		Ownership.register(function() table.insert(order, "last") end)
	end)

	local success = pcall(function() Ownership.dispose(owner) end)

	asserts.eq(success, false)

	asserts.eq(#order, 3)
	asserts.eq(order[1], "last")
	asserts.eq(order[2], "failing")
	asserts.eq(order[3], "first")

	local successAgain = pcall(function() Ownership.dispose(owner) end)

	asserts.eq(successAgain, true)
	asserts.eq(#order, 3)
end)

test.case("registering cleanup on a disposed owner does not track dependencies", function(asserts)

	local owner = Ownership.create()
	local value, setValue = signal(0)
	local runs = 0
	local cleanups = 0

	Ownership.dispose(owner)

	local stop = Fove.effect(function()

		runs += 1

		Ownership.run(owner, function()

			Ownership.register(function() value(); cleanups += 1 end)
		end)
	end)

	asserts.eq(runs, 1)
	asserts.eq(cleanups, 1)

	setValue(1)

	asserts.eq(runs, 1)
	asserts.eq(cleanups, 1)

	stop()
end)

test.case("computed disposed while checking its dependencies cannot be reused", function(asserts)

	local owner = Ownership.create()
	local trigger, setTrigger = signal(0)
	local value: (() -> number)? = nil

	local dependency = computed(function()
		if trigger() == 1 then Ownership.dispose(owner) end

		return 0
	end)

	Ownership.run(owner, function() value = computed(function() return dependency() end) end)

	local read = assert(value, "computed is nil")
	asserts.eq(read(), 0)

	setTrigger(1)

	for _=1, 2 do

		local success, err = pcall(read)

		asserts.eq(success, false)
		asserts.strContains(tostring(err), "disposed computed")
	end
end)

test.case("computed disposed after a failure never exposes its internal value", function(asserts)

	local tick, setTick = signal(0)
	local stop: (() -> ())? = nil
	local outer: (() -> number)? = nil

	local inner = computed(function()
		Fove.onCleanup(function() (stop:: () -> ())() end)

		return tick()
	end)

	stop = Fove.effect(function()
		outer = computed(function(): number
			local value = inner()
			if value == 0 then error("failed read", 0) end

			return value
		end)
	end)

	local read = assert(outer, "computed is nil")
	local success, err = pcall(read)

	asserts.eq(success, false)
	asserts.eq(err, "failed read")

	setTick(1)

	local successAgain, errAgain = pcall(read)

	asserts.eq(successAgain, false)
	asserts.strContains(tostring(errAgain), "disposed computed")
end)

test.case("effects are notified when a computed is disposed while checking its dependencies", function(asserts)

	local owner = Ownership.create()
	local trigger, setTrigger = signal(0)
	local value: (() -> number)? = nil
	local results = {}

	local dependency = computed(function()
		if trigger() == 1 then Ownership.dispose(owner) end

		return trigger()
	end)

	Ownership.run(owner, function() value = computed(function() return dependency() end) end)

	local read = assert(value, "computed is nil")

	Fove.effect(function()
		local _,result = pcall(read)

		table.insert(results, tostring(result))
	end)

	setTrigger(1)

	asserts.eq(#results, 2)
	asserts.eq(results[1], "0")
	asserts.strContains(results[2], "disposed computed")
end)

test.case("computed disposed by its own cleanup does not recalculate", function(asserts)

	local owner = Ownership.create()
	local source, setSource = signal(0)
	local value: (() -> number)? = nil
	local runs = 0

	Ownership.run(owner, function()
		value = computed(function()
			runs += 1

			Fove.onCleanup(function() Ownership.dispose(owner) end)

			return source()
		end)
	end)

	local read = assert(value, "computed is nil")
	asserts.eq(read(), 0)

	setSource(1)

	local success, err = pcall(read)

	asserts.eq(success, false)
	asserts.strContains(tostring(err), "disposed computed")
	asserts.eq(runs, 1)
end)

test.case("computed disposed during its evaluation never returns a value", function(asserts)

	local owner = Ownership.create()
	local source, setSource = signal(0)
	local value: (() -> { alive: boolean })? = nil

	Ownership.run(owner, function()
		value = computed(function()
			local resource = { alive = true }

			Fove.onCleanup(function() resource.alive = false end)
			if source() == 1 then Ownership.dispose(owner) end

			return resource
		end)
	end)

	local read = assert(value, "computed is nil")
	asserts.eq(read().alive, true)

	setSource(1)

	for _=1, 2 do

		local success, err = pcall(read)

		asserts.eq(success, false)
		asserts.strContains(tostring(err), "disposed computed")
	end
end)

test.case("computed disposed during its evaluation preserves the callback error", function(asserts)

	local owner = Ownership.create()
	local source, setSource = signal(0)
	local value: (() -> number)? = nil

	Ownership.run(owner, function()
		value = computed(function()
			if source() == 0 then return 0 end

			Ownership.dispose(owner)
			error("evaluation failed", 0)
		end)
	end)

	local read = assert(value, "computed is nil")
	asserts.eq(read(), 0)

	setSource(1)

	local success, err = pcall(read)

	asserts.eq(success, false)
	asserts.eq(err, "evaluation failed")

	local successAgain, errAgain = pcall(read)

	asserts.eq(successAgain, false)
	asserts.strContains(tostring(errAgain), "disposed computed")
end)

test.case("disposal during an evaluation is reported regardless of how the reader was invalidated", function(asserts)

	for _,touchOther in { false, true } do

		local owner = Ownership.create()
		local source, setSource = signal(0)
		local other, setOther = signal(0)
		local value: (() -> number)? = nil
		local seen = {}

		Ownership.run(owner, function()
			value = computed(function()
				local current = source()
				if current == 1 then Ownership.dispose(owner) end

				return current
			end)
		end)

		local read = assert(value, "computed is nil")

		Fove.effect(function()
			other()
			table.insert(seen, read())
		end)

		local success, err = pcall(Fove.batch, function()
			setSource(1)
			if not touchOther then return end

			setOther(1)
			setOther(0)
		end)

		asserts.eq(success, false)
		asserts.strContains(tostring(err), "disposed computed")
		asserts.eq(#seen, 1)
	end
end)

test.case("every reader sees the disposal in the same update", function(asserts)

	local owner = Ownership.create()
	local source, setSource = signal(0)
	local other, setOther = signal(0)
	local value: (() -> number)? = nil
	local results = {}

	Ownership.run(owner, function()
		value = computed(function()
			local current = source()
			if current == 1 then Ownership.dispose(owner) end

			return current
		end)
	end)

	local read = assert(value, "computed is nil")

	for _=1, 2 do

		Fove.effect(function()
			other()

			local _,result = pcall(read)

			table.insert(results, tostring(result))
		end)
	end

	table.clear(results)

	Fove.batch(function()
		setSource(1)

		setOther(1)
	end)

	asserts.eq(#results, 2)
	asserts.strContains(results[1], "disposed computed")
	asserts.strContains(results[2], "disposed computed")
end)

test.case("the error of a disposed computed reaches its reader regardless of how the reader was invalidated", function(asserts)

	for _,inCleanup in { false, true } do
		for _,touchOther in { false, true } do

			local owner = Ownership.create()
			local source, setSource = signal(0)
			local other, setOther = signal(0)
			local value: (() -> number)? = nil

			local function failDisposed(): ()
				Ownership.dispose(owner)
				error("original error", 0)
			end

			Ownership.run(owner, function()
				value = computed(function()
					if inCleanup then Fove.onCleanup(failDisposed) end
					if source() == 1 then failDisposed() end

					return source()
				end)
			end)

			local read = assert(value, "computed is nil")

			local reader = computed(function()
				other()

				return read()
			end)

			asserts.eq(reader(), 0)

			setSource(1)

			if touchOther then
				setOther(1)
				setOther(0)
			end

			local success, err = pcall(reader)

			asserts.eq(success, false)
			asserts.eq(err, "original error")

			local successAgain, errAgain = pcall(read)

			asserts.eq(successAgain, false)
			asserts.strContains(tostring(errAgain), "disposed computed")
		end
	end
end)

test.case("a reader disposed by its dependency reports its own cleanup error", function(asserts)

	for _,invalidateReader in { false, true } do
		for _,touchOther in { false, true } do

			local owner = Ownership.create()
			local source, setSource = signal(0)
			local other, setOther = signal(0)
			local value: (() -> number)? = nil
			local cleanups = 0

			Ownership.run(owner, function()
				local dependency = computed(function()
					if source() == 1 then Ownership.dispose(owner) end

					return source()
				end)

				value = computed(function()
					other()

					Fove.onCleanup(function()
						cleanups += 1

						Ownership.dispose(owner)
						error("cleanup failed", 0)
					end)

					return dependency()
				end)

				-- Cleanups run in reverse order, so this one invalidates the reader before it is disposed
				if invalidateReader then Fove.onCleanup(function() setOther(2) end) end
			end)

			local read = assert(value, "computed is nil")
			asserts.eq(read(), 0)

			setSource(1)

			if touchOther then
				setOther(1)
				setOther(0)
			end

			local success, err = pcall(read)

			asserts.eq(success, false)
			asserts.eq(err, "cleanup failed")
			asserts.eq(cleanups, 1)

			local successAgain, errAgain = pcall(read)

			asserts.eq(successAgain, false)
			asserts.strContains(tostring(errAgain), "disposed computed")
		end
	end
end)

test.case("a reader can catch the error of a computed disposed while checking its dependencies", function(asserts)

	local owner = Ownership.create()
	local source, setSource = signal(0)
	local value: (() -> number)? = nil

	Ownership.run(owner, function()
		value = computed(function()
			if source() == 0 then return 0 end

			Ownership.dispose(owner)
			error("original error", 0)
		end)
	end)

	local read = assert(value, "computed is nil")

	local reader = computed(function()
		local _,result = pcall(read)

		return tostring(result)
	end)

	asserts.eq(reader(), "0")

	setSource(1)

	asserts.eq(reader(), "original error")
end)

test.case("a reader that abandons a disposed computed does not receive its error", function(asserts)

	local owner = Ownership.create()
	local source, setSource = signal(0)
	local value: (() -> number)? = nil

	Ownership.run(owner, function()
		value = computed(function()
			if source() == 0 then return 0 end

			Ownership.dispose(owner)
			error("original error", 0)
		end)
	end)

	local read = assert(value, "computed is nil")

	local reader = computed(function()
		if Fove.untrack(source) == 1 then return "abandoned" end

		return tostring(read())
	end)

	asserts.eq(reader(), "0")

	setSource(1)

	asserts.eq(reader(), "abandoned")

	local success, err = pcall(read)

	asserts.eq(success, false)
	asserts.eq(err, "original error")

	local successAgain, errAgain = pcall(read)

	asserts.eq(successAgain, false)
	asserts.strContains(tostring(errAgain), "disposed computed")
end)

test.case("disposing a computed does not notify its readers", function(asserts)

	local owner = Ownership.create()
	local other, setOther = signal(0)
	local value: (() -> string)? = nil

	Ownership.run(owner, function() value = computed(function() return "cached" end) end)

	local read = assert(value, "computed is nil")

	local reader = computed(function()
		other()

		return read()
	end)

	asserts.eq(reader(), "cached")

	Ownership.dispose(owner)

	asserts.eq(reader(), "cached")

	setOther(1)

	local success, err = pcall(reader)

	asserts.eq(success, false)
	asserts.strContains(tostring(err), "disposed computed")
end)