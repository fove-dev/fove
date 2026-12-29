--!strict

local signal = require(`../core/signal`)
local effect = require(`../core/effect`)
local computed = require(`../core/computed`)
local untrack = require(`../core/untrack`)
local Ownership = require(`../core/internal/ownership`)
local Children = require(`./internal/children`)
local mount = require(`./mount`)

type Component<T> = (item: () -> T, index: () -> number) -> ...mount.Children?
type GetKey<T> = (item: T) -> unknown
type Indexes = { [unknown]: number }

type Snapshot<T> = {
	list: { T },
	keys: { unknown },
	indexes: Indexes,
}

type Entry<T> = {
	root: mount.Root,
	setItem: (item: T) -> (),
	setIndex: (index: number) -> (),
}

const INVALID_LIST = "each items must return a list without gaps"

local function readKeys<T>(list: { T }, getKey: GetKey<T>?): ({ unknown }, Indexes)

	if type(list) ~= 'table' then error(INVALID_LIST, 0) end

	local count = 0
	for _ in list do count += 1 end

	local keys: { unknown } = table.create(count)
	local indexes: Indexes = {}

	for index = 1, count do

		local item = list[index]
		if item == nil then error(INVALID_LIST, 0) end

		local key: unknown = if getKey then getKey(item) else item
		if key == nil or key ~= key then error("each keys cannot be nil or NaN", 0) end
		if indexes[key] then error(`each keys must be unique, but {key} appears more than once`, 0) end

		indexes[key] = index
		keys[index] = key
	end

	return keys, indexes
end

local function each<T>(items: () -> { T }, component: Component<T>, getKey: GetKey<T>?): Children.Dynamic

	if type(items) ~= 'function' then error("each items must be a function, such as a signal getter", 2) end

	local function attach(target: Instance): ()
		local entries: { [unknown]: Entry<T> } = {}
		local keys: { unknown } = {}
		local owner = Ownership.create()

		local function create(item: T, index: number): Entry<T>
			local getItem, setItem = signal(item)
			local getIndex, setIndex = signal(index)
			local root = mount(target, function() return component(getItem, getIndex) end)

			return { root = root, setItem = setItem, setIndex = setIndex }
		end

		local function removeMissing(indexes: Indexes): ()
			local failed = false
			local firstError: unknown = nil

			for position = #keys, 1, -1 do

				local key = keys[position]
				local entry = entries[key]
				if entry == nil or indexes[key] then continue end

				entries[key] = nil

				local success, err = pcall(entry.root.destroy, entry.root)
				if success or failed then continue end

				failed = true
				firstError = err
			end

			if not failed then return end

			error(firstError, 0)
		end

		-- Cleanups and components can change the list, and creating an item that is already gone could fail for no reason
		local function removeOutdated(read: () -> Snapshot<T>): Snapshot<T>
			local snapshot: Snapshot<T>

			repeat
				snapshot = read()
				removeMissing(snapshot.indexes)
			until owner.disposed or read() == snapshot

			return snapshot
		end

		local function reconcile(snapshot: Snapshot<T>, read: () -> Snapshot<T>): ()
			keys = snapshot.keys

			-- Items added meanwhile wait for the next run, where the scheduler can stop an endless update
			for _,key in keys do

				local index = snapshot.indexes[key]
				if index == nil then continue end

				local item = snapshot.list[index]
				local entry = entries[key]
				if entry then
					entry.setItem(item)
					entry.setIndex(index)
					continue
				end

				local created = create(item, index)

				-- The component may have destroyed the root that owns this list
				if owner.disposed then created.root:destroy(); return end

				entries[key] = created

				if read() == snapshot then continue end

				snapshot = removeOutdated(read)
				if not owner.disposed then continue end

				return
			end

			return
		end

		Ownership.register(function()

			Ownership.dispose(owner)
		end)

		Ownership.run(owner, function()

			Ownership.register(function()

				removeMissing {}
			end)

			-- A computed owns the cleanups registered by these callbacks, so their errors reach the effect below
			local read = computed(function(): Snapshot<T>
				local list = items()
				local newKeys, indexes = untrack(function() return readKeys(list, getKey) end)

				return { list = list, keys = newKeys, indexes = indexes }
			end)

			effect(function()
				local success, err = pcall(function()
					local snapshot = removeOutdated(read)

					if owner.disposed then return end

					untrack(function() reconcile(snapshot, read) end)
				end)

				if success then return end

				-- A failed effect never runs again, so nothing it kept alive should outlive it
				pcall(Ownership.dispose, owner)
				error(err, 0)
			end)
		end)
	end

	return { attach = attach }
end

return each