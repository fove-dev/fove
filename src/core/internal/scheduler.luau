--!strict

type Callback = () -> ()

const MAX_RUNS_PER_FLUSH = 1000

local runCounts: { [Callback]: number } = {}
local queue: { Callback } = {}
local orders: { [Callback]: number } = {}
local flushing = false
local batchDepth = 0
local position = 0
local lastOrder = 0

local Scheduler = {}

local function insert(callback: Callback, order: number): ()

	-- Entries up to position have already been taken by the current flush
	local low = position + 1
	local high = #queue + 1

	while low < high do

		local middle = (low + high) // 2
		if orders[queue[middle]] > order then high = middle; continue end

		low = middle + 1
	end

	orders[callback] = order
	table.insert(queue, low, callback)
end

function Scheduler.nextOrder(): number

	lastOrder += 1

	return lastOrder
end

-- Lower orders run first. Effects are ordered by creation, so a parent disposes its nested effects before they can run stale
function Scheduler.enqueue(callback: () -> (), order: number?): ()

	if orders[callback] then return end

	insert(callback, order or Scheduler.nextOrder())

	if flushing or batchDepth > 0 then return end

	Scheduler.flush()
end

function Scheduler.flush(): ()

	if flushing or batchDepth > 0 then return end
	flushing = true

	local failed: boolean = false
	local firstError: any = nil

	while position < #queue do

		position += 1

		local callback = queue[position]
		orders[callback] = nil

		local runs = (runCounts[callback] or 0) + 1
		runCounts[callback] = runs

		if runs > MAX_RUNS_PER_FLUSH then
			firstError = (not failed) and "Fove: reactive update loop detected" or firstError
			failed = true
			continue
		end

		local success, err = pcall(callback)
		if not (success or failed) then
			failed = true
			firstError = firstError or err
		end
	end

	table.clear(queue)
	table.clear(orders)
	table.clear(runCounts)

	position = 0
	flushing = false

	if not failed then return end

	error(firstError, 0)
end

function Scheduler.beginBatch(): ()

	batchDepth += 1
end

function Scheduler.endBatch(): ()

	if batchDepth == 0 then error("cannot end a batch that was not started", 2) end
	batchDepth -= 1

	if batchDepth ~= 0 then return end

	Scheduler.flush()
end

return Scheduler