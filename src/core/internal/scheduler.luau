--!strict

local Types = require(`./types`)
local Context = require(`./context`)

type Job = Types.Job

const MAX_RUNS_PER_FLUSH = 1000

local queue: { Job } = {}
local count = 0
local position = 0
local sorted = true
local flushing = false
local batchDepth = 0
local lastFlush = 0
local lastOrder = 0

local failed = false
local firstError: any = nil

local Scheduler = {}

local function insert(job: Job): ()

	-- Entries up to position have already been taken by the current flush
	local low = position + 1
	local high = count + 1

	while low < high do

		local middle = (low + high) // 2
		if queue[middle].order > job.order then high = middle; continue end

		low = middle + 1
	end

	table.insert(queue, low, job)
end

-- Sorting plain numbers avoids calling a comparator for every pair
local function sort(): ()

	local orders: { number } = table.create(count, 0)
	local jobs: { [number]: Job } = {}

	for index, job in queue do

		orders[index] = job.order
		jobs[job.order] = job
	end

	table.sort(orders)

	for index, order in orders do

		queue[index] = jobs[order]
	end

	sorted = true
end

function Scheduler.nextOrder(): number

	lastOrder += 1

	return lastOrder
end

-- Lower orders run first. Effects are ordered by creation, so a parent disposes its nested effects before they can run stale
function Scheduler.enqueue(job: Job): ()

	if count > position and queue[count].order > job.order then
		if flushing then insert(job); count += 1; return end

		sorted = false
	end

	count += 1
	queue[count] = job
end

local function fail(err: unknown): ()

	if failed then return end

	failed = true
	firstError = err
end

local function drain(): ()

	local flush = lastFlush

	while position < count do

		position += 1

		local job = queue[position]
		local runs = if job.flush == flush then job.runs + 1 else 1

		job.flush = flush
		job.runs = runs

		local success, err = job.update(job, runs > MAX_RUNS_PER_FLUSH)
		if success then continue end

		fail(err)
	end
end

-- Returns the first error instead of throwing, so callers can decide which error takes precedence
function Scheduler.flush(): (boolean, unknown)

	if flushing or batchDepth > 0 or count == 0 then return true, nil end
	if not sorted then sort() end

	flushing = true
	lastFlush += 1

	local observer = Context.getObserver()
	local owner = Context.getOwner()

	-- Jobs report their own errors. Anything thrown here, such as a stack overflow, must not stop the remaining ones
	while position < count do
		local success, err = pcall(drain)
		if success then break end

		Context.restore(observer, owner)
		fail(err)
	end

	table.clear(queue)

	local success = not failed
	local err = firstError

	count = 0
	position = 0
	flushing = false
	failed = false
	firstError = nil

	return success, err
end

function Scheduler.beginBatch(): ()

	batchDepth += 1
end

function Scheduler.endBatch(): (boolean, unknown)

	if batchDepth == 0 then error("cannot end a batch that was not started", 2) end
	batchDepth -= 1

	return Scheduler.flush()
end

return Scheduler