--!strict

local Scheduler = require(`./scheduler`)
local Context = require(`./context`)
local Types = require(`./types`)

local untrack = require(`../untrack`)

type Owner = Types.Owner

local Ownership = {}

function Ownership.create(): Owner

	return {
		disposables = false:: false,
		disposed = false,
	}
end

function Ownership.register(dispose: () -> ()): ()

	local owner = Context.getOwner()
	if owner == nil then return end
	if owner.disposed then untrack(dispose); return end

	local disposables = owner.disposables
	if disposables then table.insert(disposables, dispose); return end

	owner.disposables = { dispose }
end

function Ownership.clear(owner: Owner): (boolean, unknown)

	local disposables = owner.disposables
	if not disposables then return true, nil end

	owner.disposables = false

	-- What a cleanup creates ends with it, instead of joining the owner that happens to be active
	local temporary = Ownership.create()

	local previousObserver = Context.setObserver(nil)
	local previousOwner = Context.setOwner(temporary)

	local firstError: any = nil
	local failed: boolean = false

	for index = #disposables, 1, -1 do

		local success, err = pcall(disposables[index])

		if temporary.disposables then
			local nestedSuccess, nestedErr = Ownership.clear(temporary)
			if success then success, err = nestedSuccess, nestedErr end
		end

		if success or failed then continue end

		failed = true
		firstError = err
	end

	Context.restore(previousObserver, previousOwner)

	return not failed, firstError
end

function Ownership.dispose(owner: Owner): ()

	if owner.disposed then return end
	owner.disposed = true

	if not owner.disposables then return end

	-- What a cleanup writes must not reach effects that are still waiting to be disposed
	Scheduler.beginBatch()

	local success, err = Ownership.clear(owner)
	local flushSuccess, flushErr = Scheduler.endBatch()
	if success and flushSuccess then return end

	error(if not success then err else flushErr, 0)
end

function Ownership.run(owner: Owner, callback: ()->()): ()

	local previous = Context.setOwner(owner)
	local success, result = pcall(callback)

	Context.setOwner(previous)

	if success then return end

	error(result, 0)
end

return Ownership