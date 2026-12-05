--!strict

local Context = require(`./context`)
local Types = require(`./types`)

local untrack = require(`../untrack`)

type Owner = Types.Owner

local Ownership = {}

function Ownership.create(): Owner
    
    return {
        disposables = {},
        disposed = false,
    }
end

function Ownership.register(dispose: () -> ()): ()

    local owner = Context.getOwner()
    if owner == nil then return end
    if owner.disposed then untrack(dispose); return end

    table.insert(owner.disposables, dispose)
end

function Ownership.dispose(owner: Owner): ()

    if owner.disposed then return end
    owner.disposed = true

    local previous = Context.setObserver(nil)

    local firstError: any = nil
    local failed: boolean = false

    for index = #owner.disposables, 1, -1 do

        local success, err = pcall(owner.disposables[index])
        if success or failed then continue end

        failed = true
        firstError = err
    end

    table.clear(owner.disposables)

    Context.setObserver(previous)

    if not failed then return end

    error(firstError, 0)
end

function Ownership.run(owner: Owner, callback: ()->()): ()
	
    local previous = Context.setOwner(owner)
	local success, result = pcall(callback)

	Context.setOwner(previous)

	if success then return end

	error(result, 0)
end

return Ownership