--!strict

local test = require(`@std/test`)

local Fove = require(`../src`)
local Context = require(`../src/core/internal/context`)
local Ownership = require(`../src/core/internal/ownership`)
local Types = require(`../src/core/internal/types`)

type Observer = Types.Observer
type Owner = Types.Owner
type Read = (index: number) -> number

const GRAPHS = 2000
const KINDS = { "sum", "branch", "failing", "remainder" }

const FAILURE = "expected failure"
const CLEANUP_FAILURE = "cleanup failure"
const DISPOSED = "cannot read a disposed computed"

local function findBrokenEdge(observers: { [Observer]: boolean }): string?

	for observer in observers do
		for index, source in observer.dependencies do

			local slot = observer.slots[index]

			if source.subscribers[slot] ~= observer then return "a dependency lost its subscriber" end
			if source.positions[slot] ~= index then return "an edge points to the wrong position" end
		end
	end

	return nil
end

local function runLifecycle(seed: number): string?

	math.randomseed(seed)

	local random = math.random
	local signalCount = random(1, 3)
	local total = signalCount

	local values: { number } = {}
	local getters: { () -> number } = {}
	local setters: { (number) -> () } = {}
	local formulas: { [number]: (Read) -> number } = {}
	local owners: { [number]: Owner } = {}
	local observers: { [Observer]: boolean } = {}
	local problem: string? = nil
	local disposals = 0

	local version = 0
	local readVersion, setVersion = Fove.signal(version)
	local evaluating: { [number]: boolean } = {}
	local unreported: { [number]: boolean } = {}

	local function read(index: number): number
		local success, result = pcall(getters[index])
		if success then return result end
		if tostring(result) == `{CLEANUP_FAILURE} {index}` then unreported[index] = nil end

		error(result, 0)
	end

	local function expected(index: number): number
		if index <= signalCount then return values[index] end
		if owners[index].disposed then error(DISPOSED, 0) end

		return formulas[index](expected)
	end

	local function disposeOwner(index: number): ()
		local owner = owners[index]
		if owner == nil or owner.disposed then return end

		disposals += 1
		pcall(Ownership.dispose, owner)
	end

	local function observe(get: Read, index: number): string
		local success, result = pcall(get, index)

		if success then
			if type(result) ~= 'number' then problem = `a read returned a {type(result)}` end

			return tostring(result)
		end

		local message = tostring(result)

		if string.find(message, DISPOSED, 1, true) then return DISPOSED end
		if string.find(message, CLEANUP_FAILURE, 1, true) then return CLEANUP_FAILURE end
		if message ~= FAILURE then problem = `unexpected error: {message}` end

		return message
	end

	local function register(): ()
		local observer = Context.getObserver()
		if observer then observers[observer] = true end
	end

	local function create(): ()
		total += 1

		local index = total
		local first, second = random(1, index - 1), random(1, index - 1)
		local kind = KINDS[random(1, #KINDS)]
		local target = random(index, index + 2)
		local trigger = random(0, 8)
		local inCleanup = random(1, 2) == 1
		local cleanupFails = random(1, 2) == 1

		local function formula(get: Read): number
			local value = get(first)

			if kind == "sum" then return value + get(second) end
			if kind == "branch" then return if value % 2 == 0 then get(second) else value end
			if kind == "failing" and value % 3 == 0 then error(FAILURE, 0) end

			return value % 4
		end

		local owner = Ownership.create()

		formulas[index] = formula
		owners[index] = owner

		Ownership.run(owner, function()
			getters[index] = Fove.computed(function()
				register()
				readVersion()

				Fove.onCleanup(function()
					if not cleanupFails or not owner.disposed then return end
					if not evaluating[index] then unreported[index] = true end

					error(`{CLEANUP_FAILURE} {index}`, 0)
				end)

				evaluating[index] = true

				if inCleanup then
					Fove.onCleanup(function() if trigger < 4 then disposeOwner(target) end end)
				elseif trigger == values[1] then
					disposeOwner(target)
				end

				local success, result = pcall(formula, read)
				evaluating[index] = nil

				if not success then error(result, 0) end

				return result
			end)

			-- Runs before the computed is disposed, so its readers are invalidated in the middle of the disposal
			Fove.onCleanup(function()
				if next(evaluating) then return end

				version += 1
				setVersion(version)
			end)

			if random(1, 3) > 1 then return end

			Fove.effect(function()
				register()
				observe(read, random(1, index))
			end)
		end)
	end

	for index = 1, signalCount do

		values[index] = random(0, 5)
		getters[index], setters[index] = Fove.signal(values[index])
	end

	for _=1, random(2, 5) do create() end

	for _=1, random(5, 25) do

		local action = random(1, 6)

		if action <= 2 then create() end
		if action == 3 and total > signalCount then disposeOwner(random(signalCount + 1, total)) end

		if action >= 4 then
			local index = random(1, signalCount)

			values[index] = random(0, 5)
			setters[index](values[index])
		end

		local index = random(1, total)
		local owner = owners[index]
		local previousDisposals = disposals

		unreported[index] = nil

		local result = ""

		-- Batched so effects cannot dispose the computed between the read and the checks
		Fove.batch(function()
			result = observe(read, index)

			if unreported[index] then problem = "a read lost the cleanup error of its computed" end
			if owner == nil or not owner.disposed then return end

			if string.find(result, "^%-?%d") then problem = `read {result} from a disposed computed` end
			if observe(read, index) ~= DISPOSED then problem = "a disposed computed reported its error twice" end
		end)

		local wanted = observe(expected, index)

		-- Disposal does not notify readers, so a cached value may outlive a disposed dependency
		local comparable = disposals == previousDisposals and wanted ~= DISPOSED

		if comparable and result ~= wanted then return `read {result} instead of {wanted}` end
		if problem then return problem end

		local broken = findBrokenEdge(observers)
		if broken then return broken end
	end

	for index = signalCount + 1, total do disposeOwner(index) end

	for observer in observers do

		if #observer.dependencies > 0 then return "a disposed observer kept its dependencies" end
	end

	return problem
end

test.case("random creation and disposal keep the graph consistent", function(asserts)

	for seed = 1, GRAPHS do

		local problem = runLifecycle(seed)
		asserts.eq(problem and `seed {seed}: {problem}`, nil)
	end
end)