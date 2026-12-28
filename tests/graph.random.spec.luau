--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

const GRAPHS = 1500

-- Each kind covers one behavior: shared dependencies, dynamic dependencies, unchanged values and cached errors
const KINDS = { "sum", "branch", "parity", "failing" }

const CYCLIC_KINDS = { "increment", "branch", "gate" }

type Read = (index: number) -> number

-- Builds random graphs and compares every effect and computed with a plain recalculation from the signal values
local function runGraph(seed: number): string?

	math.randomseed(seed)

	local random = math.random
	local signalCount = random(1, 5)
	local total = signalCount + random(0, 8)

	local values: { number } = {}
	local getters: { () -> number } = {}
	local setters: { (number) -> () } = {}
	local formulas: { [number]: (Read) -> number } = {}

	local function read(index: number): number
		return getters[index]()
	end

	local function expected(index: number): number
		if index <= signalCount then return values[index] end

		return formulas[index](expected)
	end

	for index = 1, signalCount do

		values[index] = random(0, 5)
		getters[index], setters[index] = Fove.signal(values[index])
	end

	for index = signalCount + 1, total do

		local first, second, third = random(1, index - 1), random(1, index - 1), random(1, index - 1)
		local kind = KINDS[random(1, #KINDS)]

		local function formula(get: Read): number
			if kind == "sum" then return get(first) + get(second) end
			if kind == "branch" then return if get(first) % 2 == 0 then get(second) else get(third) end
			if kind == "parity" then return get(first) % 2 end

			local value = get(first)
			if value % 5 == 3 then error(`failed {index}`, 0) end

			return value + 1
		end

		formulas[index] = formula
		getters[index] = Fove.computed(function() return formula(read) end)
	end

	local function observe(get: Read, first: number, second: number): string
		local success, result = pcall(get, first)
		if not success or result % 2 == 0 then return tostring(result) end

		local _,other = pcall(get, second)

		return `{result},{other}`
	end

	local problem: string? = nil
	local effects: { { first: number, second: number, seen: string, runs: number } } = {}
	local stops: { () -> () } = {}

	for _=1, random(1, 5) do

		local entry = { first = random(1, total), second = random(1, total), seen = "", runs = 0 }

		table.insert(effects, entry)
		table.insert(stops, Fove.effect(function()
			entry.runs += 1
			entry.seen = observe(read, entry.first, entry.second)
		end))
	end

	-- Nested effects must never run with a value their parent rejects
	local guard = random(1, signalCount)

	table.insert(stops, Fove.effect(function()
		if read(guard) % 3 == 0 then return end

		for _=1, random(1, 3) do

			local other = random(1, total)

			Fove.effect(function()
				pcall(read, other)

				if values[guard] % 3 == 0 then problem = "a nested effect ran stale" end

				read(guard)
			end)
		end
	end))

	for _=1, random(3, 20) do

		local previousRuns = {}
		for index, entry in effects do previousRuns[index] = entry.runs end

		Fove.batch(function()
			for _=1, random(1, 3) do

				local index = random(1, signalCount)

				values[index] = random(0, 5)
				setters[index](values[index])
			end
		end)

		for index, entry in effects do

			if entry.seen ~= observe(expected, entry.first, entry.second) then return "an effect kept an outdated value" end
			if entry.runs > previousRuns[index] + 1 then return "an effect ran more than once in a batch" end
		end

		local index = random(1, total)
		if observe(read, index, index) ~= observe(expected, index, index) then return "a read returned an outdated value" end
		if problem then return problem end
	end

	for _,stop in stops do stop() end

	return problem
end

test.case("random graphs match a plain recalculation", function(asserts)

	for seed = 1, GRAPHS do

		local problem = runGraph(seed)
		asserts.eq(problem and `seed {seed}: {problem}`, nil)
	end
end)

-- References can point anywhere, so cycles appear and disappear as the signals change
local function runCyclicGraph(seed: number): string?

	math.randomseed(seed)

	local random = math.random
	local signalCount = random(1, 3)
	local total = signalCount + random(2, 6)

	local values: { number } = {}
	local getters: { () -> number } = {}
	local setters: { (number) -> () } = {}
	local formulas: { [number]: (Read) -> number } = {}
	local visiting: { [number]: boolean } = {}

	local function read(index: number): number
		return getters[index]()
	end

	local function expected(index: number): number
		if index <= signalCount then return values[index] end
		if visiting[index] then error("circular computed dependency detected", 0) end

		visiting[index] = true

		local success, result = pcall(formulas[index], expected)
		visiting[index] = nil

		if not success then error(result, 0) end

		return result
	end

	for index = 1, signalCount do

		values[index] = random(0, 3)
		getters[index], setters[index] = Fove.signal(values[index])
	end

	for index = signalCount + 1, total do

		local condition, first, second = random(1, signalCount), random(1, total), random(1, total)
		local kind = CYCLIC_KINDS[random(1, #CYCLIC_KINDS)]

		local function formula(get: Read): number
			if kind == "increment" then return (get(first) + 1) % 5 end
			if kind == "branch" then return if get(condition) % 2 == 0 then get(first) else get(second) end

			return if get(condition) > 1 then get(first) % 3 else 1
		end

		formulas[index] = formula
		getters[index] = Fove.computed(function() return formula(read) end)
	end

	-- Any other error, such as a stack overflow, stays visible and fails the comparison
	local function observe(get: Read, index: number): string
		local success, result = pcall(get, index)
		if success then return `{type(result)} {result}` end
		if string.find(tostring(result), "circular computed dependency detected", 1, true) then return "circular" end

		return `unexpected error: {result}`
	end

	local observed = random(1, total)
	local seen = ""

	local stop = Fove.effect(function() seen = observe(read, observed) end)

	for _=1, random(3, 10) do

		local changed = random(1, signalCount)

		values[changed] = random(0, 3)
		setters[changed](values[changed])

		if seen ~= observe(expected, observed) then return "an effect kept an outdated value" end

		local index = random(1, total)
		if observe(read, index) ~= observe(expected, index) then return "a read returned an outdated value" end
	end

	stop()

	return nil
end

test.case("random graphs with cycles match a plain recalculation", function(asserts)

	for seed = 1, GRAPHS do

		local problem = runCyclicGraph(seed)
		asserts.eq(problem and `seed {seed}: {problem}`, nil)
	end
end)