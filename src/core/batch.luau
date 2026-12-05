--!strict

local Scheduler = require(`./internal/scheduler`)

local function batch(callback: () -> ()): ()

    Scheduler.beginBatch()

    local success, err = pcall(callback)
    local flushSuccess, flushErr = pcall(Scheduler.endBatch)

    if success and flushSuccess then return end

    error(if not success then err else flushErr, 0)
end

return batch