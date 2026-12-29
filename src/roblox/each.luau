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
type KeySet = { [unknown]: boolean }

type Snapshot<T> = {
	list: { T },
	keys: { unknown },
	present: KeySet,
}

type Entry<T> = {
	root: mount.Root,
	setItem: (item: T) -> (),
	setIndex: (index: number) -> (),
}

const INVALID_LIST = "each items must return a list without gaps"

local function readKeys<T>(list: { T }, getKey: GetKey<T>?): ({ unknown }, KeySet)

	if type(list) ~= 'table' then error(INVALID_LIST, 0) end

	local count = 0
	for _ in list do count += 1 end

	local keys: { unknown } = table.create(count)
	local present: KeySet = {}

	for index = 1, count do

		local item = list[index]
		if item == nil then error(INVALID_LIST, 0) end

		local key: unknown = if getKey then getKey(item) else item
		if key == nil or key ~= key then error("each keys cannot be nil or NaN", 0) end
		if present[key] then error(`each keys must be unique, but {key} appears more than once`, 0) end

		present[key] = true
		keys[index] = key
	end

	return keys, present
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

		local function removeMissing(present: KeySet): ()
			local failed = false
			local firstError: unknown = nil

			for position = #keys, 1, -1 do

				local key = keys[position]
				local entry = entries[key]
				if entry == nil or present[key] then continue end

				entries[key] = nil

				local success, err = pcall(entry.root.destroy, entry.root)
				if success or failed then continue end

				failed = true
				firstError = err
			end

			if not failed then return end

			error(firstError, 0)
		end

		local function reconcile(snapshot: Snapshot<T>): ()
			local list = snapshot.list

			removeMissing(snapshot.present)
			if owner.disposed then return end

			keys = snapshot.keys
			for index, key in keys do

				local entry = entries[key]
				if entry then
					entry.setItem(list[index])
					entry.setIndex(index)
					continue
				end

				local created = create(list[index], index)

				-- The component may have destroyed the root that owns this list
				if owner.disposed then created.root:destroy(); return end

				entries[key] = created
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
				local newKeys, present = untrack(function() return readKeys(list, getKey) end)

				return { list = list, keys = newKeys, present = present }
			end)

			effect(function()
				local success, err = pcall(function()
					local snapshot = read()

					untrack(function() reconcile(snapshot) end)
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