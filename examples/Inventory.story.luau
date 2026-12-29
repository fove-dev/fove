--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage')

local Fove = require(ReplicatedStorage.Modules.Fove)

local computed = Fove.computed
local signal = Fove.signal
local batch = Fove.batch
local story = Fove.story
local each = Fove.each
local show = Fove.show
local new = Fove.new

type Item = { id: string, name: string, color: Color3, amount: number }

const PANEL_COLOR = Color3.fromRGB(24, 26, 33)
const SLOT_COLOR = Color3.fromRGB(39, 42, 53)
const SELECTED_COLOR = Color3.fromRGB(66, 72, 98)
const ACCENT_COLOR = Color3.fromRGB(94, 129, 244)
const TEXT_COLOR = Color3.fromRGB(240, 241, 245)
const MUTED_COLOR = Color3.fromRGB(154, 159, 176)
const FULL_COLOR = Color3.fromRGB(244, 112, 104)

const CATALOG: { Item } = {
	{ id = "key", name = "Key", color = Color3.fromRGB(240, 200, 90), amount = 1 },
	{ id = "gem", name = "Gem", color = Color3.fromRGB(167, 120, 240), amount = 2 },
	{ id = "herb", name = "Herb", color = Color3.fromRGB(104, 194, 120), amount = 4 },
	{ id = "bomb", name = "Bomb", color = Color3.fromRGB(110, 114, 130), amount = 2 },
	{ id = "sword", name = "Sword", color = Color3.fromRGB(148, 163, 184), amount = 1 },
	{ id = "arrow", name = "Arrow", color = Color3.fromRGB(214, 164, 96), amount = 12 },
	{ id = "potion", name = "Potion", color = Color3.fromRGB(239, 98, 118), amount = 3 },
	{ id = "shield", name = "Shield", color = Color3.fromRGB(94, 160, 236), amount = 1 },
}

local function getId(item: Item): string

	return item.id
end

local function findItem(items: { Item }, id: string?): Item?

	for _,item in items do

		if item.id == id then return item end
	end

	return nil
end

local function withAmount(item: Item, amount: number): Item

	local copy = table.clone(item)
	copy.amount = amount

	return copy
end

local function Button(props: { text: any, position: UDim2, size: UDim2, color: Color3, activated: () -> () })

	return new 'TextButton' {
		Position = props.position,
		Size = props.size,
		BackgroundColor3 = props.color,
		Font = Enum.Font.GothamMedium,
		Text = props.text,
		TextColor3 = TEXT_COLOR,
		TextSize = 14,
		Activated = props.activated,

		children = new 'UICorner' { CornerRadius = UDim.new(0, 8) },
	}
end

local function Label(props: { text: any, position: UDim2, size: UDim2, color: any, textSize: number, alignment: Enum.TextXAlignment })

	return new 'TextLabel' {
		Position = props.position,
		Size = props.size,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = props.text,
		TextColor3 = props.color,
		TextSize = props.textSize,
		TextXAlignment = props.alignment,
	}
end

local function Inventory(controls: { [string]: any })

	local items, setItems = signal { CATALOG[1], CATALOG[2], CATALOG[3] }
	local selectedId, setSelectedId = signal(nil:: string?)
	local sorted, setSorted = signal(false)

	local selectedItem = computed(function() return findItem(items(), selectedId()) end)

	local visibleItems = computed(function()
		if not sorted() then return items() end

		local copy = table.clone(items())
		table.sort(copy, function(a: Item, b: Item) return a.name < b.name end)

		return copy
	end)

	local function isFull(): boolean

		return #items() >= controls.capacity()
	end

	local function replaceItem(replacement: Item)
		local copy = table.clone(items())

		for index, item in copy do

			if item.id == replacement.id then copy[index] = replacement end
		end

		setItems(copy)
	end

	local function addItem()
		local picked = CATALOG[math.random(#CATALOG)]
		local owned = findItem(items(), picked.id)

		if owned then replaceItem(withAmount(owned, owned.amount + 1)); return end
		if isFull() then return end

		local copy = table.clone(items())
		table.insert(copy, withAmount(picked, 1))

		setItems(copy)
	end

	local function useSelectedItem()
		local item = selectedItem()
		if item == nil then return end
		if item.amount > 1 then replaceItem(withAmount(item, item.amount - 1)); return end

		local copy = table.clone(items())
		table.remove(copy, table.find(copy, item))

		batch(function()
			setItems(copy)
			setSelectedId(nil)
		end)
	end

	local function Slot(item: () -> Item, index: () -> number)
		local id = item().id

		return new 'TextButton' {
			Name = id,
			LayoutOrder = index,
			AutoButtonColor = false,
			BackgroundColor3 = function() return if selectedId() == id then SELECTED_COLOR else SLOT_COLOR end,
			Text = "",
			Activated = function() setSelectedId(id) end,

			children = {
				new 'UICorner' { CornerRadius = UDim.new(0, 10) },

				new 'Frame' {
					AnchorPoint = Vector2.new(0.5, 0),
					Position = UDim2.new(0.5, 0, 0, 14),
					Size = UDim2.fromOffset(28, 28),
					BackgroundColor3 = item().color,

					children = new 'UICorner' { CornerRadius = UDim.new(0, 8) },
				},

				Label {
					text = function() return `x{item().amount}` end,
					position = UDim2.fromOffset(0, 4),
					size = UDim2.new(1, -7, 0, 12),
					color = MUTED_COLOR,
					textSize = 11,
					alignment = Enum.TextXAlignment.Right,
				},

				Label {
					text = item().name,
					position = UDim2.new(0, 0, 1, -26),
					size = UDim2.new(1, 0, 0, 18),
					color = TEXT_COLOR,
					textSize = 12,
					alignment = Enum.TextXAlignment.Center,
				},
			},
		}
	end

	local function Details()
		local function describe(): string
			local item = selectedItem():: Item

			return `{item.name}, {item.amount} left`
		end

		return {
			Label {
				text = describe,
				position = UDim2.fromOffset(0, 292),
				size = UDim2.new(1, -90, 0, 36),
				color = TEXT_COLOR,
				textSize = 14,
				alignment = Enum.TextXAlignment.Left,
			},

			Button {
				text = "Use",
				position = UDim2.new(1, -80, 0, 292),
				size = UDim2.fromOffset(80, 36),
				color = ACCENT_COLOR,
				activated = useSelectedItem,
			},
		}
	end

	local function Hint()

		return Label {
			text = "Select an item to use it",
			position = UDim2.fromOffset(0, 292),
			size = UDim2.new(1, 0, 0, 36),
			color = MUTED_COLOR,
			textSize = 14,
			alignment = Enum.TextXAlignment.Left,
		}
	end

	local function EmptyMessage()

		return Label {
			text = "Your inventory is empty",
			position = UDim2.fromOffset(0, 40),
			size = UDim2.new(1, 0, 0, 244),
			color = MUTED_COLOR,
			textSize = 14,
			alignment = Enum.TextXAlignment.Center,
		}
	end

	local function Panel()

		return new 'Frame' {
			Name = "Inventory",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(360, 412),
			BackgroundColor3 = PANEL_COLOR,

			children = {
				new 'UICorner' { CornerRadius = UDim.new(0, 14) },

				new 'UIPadding' {
					PaddingTop = UDim.new(0, 16),
					PaddingBottom = UDim.new(0, 16),
					PaddingLeft = UDim.new(0, 16),
					PaddingRight = UDim.new(0, 16),
				},

				Label {
					text = controls.title,
					position = UDim2.new(),
					size = UDim2.new(1, -70, 0, 28),
					color = TEXT_COLOR,
					textSize = 20,
					alignment = Enum.TextXAlignment.Left,
				},

				Label {
					text = function() return `{#items()}/{controls.capacity()}` end,
					position = UDim2.new(1, -70, 0, 0),
					size = UDim2.fromOffset(70, 28),
					color = function() return if isFull() then FULL_COLOR else MUTED_COLOR end,
					textSize = 14,
					alignment = Enum.TextXAlignment.Right,
				},

				new 'ScrollingFrame' {
					Name = "Slots",
					Position = UDim2.fromOffset(0, 40),
					Size = UDim2.new(1, 0, 0, 244),
					AutomaticCanvasSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					CanvasSize = UDim2.new(),
					ScrollBarThickness = 4,

					children = {
						new 'UIGridLayout' {
							CellPadding = UDim2.fromOffset(8, 8),
							CellSize = UDim2.fromOffset(76, 76),
							SortOrder = Enum.SortOrder.LayoutOrder,
						},

						each(visibleItems, Slot, getId),
					},
				},

				show(function() return #items() == 0 end, EmptyMessage),
				show(selectedItem, Details, Hint),

				Button {
					text = "Add random item",
					position = UDim2.new(0, 0, 1, -36),
					size = UDim2.new(0.5, -4, 0, 36),
					color = SLOT_COLOR,
					activated = addItem,
				},

				Button {
					text = function() return if sorted() then "Sorted by name" else "Sort by name" end,
					position = UDim2.new(0.5, 4, 1, -36),
					size = UDim2.new(0.5, -4, 0, 36),
					color = SLOT_COLOR,
					activated = function() setSorted(not sorted()) end,
				},
			},
		}
	end

	return show(controls.open, Panel)
end

return story (Inventory) { title = "Inventory", capacity = 6, open = true }