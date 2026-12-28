<p align="center">
  <img src="./assets/fove.png" width="140" alt="Fove">
</p>

<h1 align="center">Fove</h1>

<p align="center">
  A reactive UI framework for Luau.
</p>

---

## About

Fove is an open-source reactive UI framework for Luau.

## Status

Fove is currently in early development.

## Example

A button that counts its clicks:

```luau
local ReplicatedStorage = game:GetService('ReplicatedStorage')
local Players = game:GetService('Players')

local Fove = require(ReplicatedStorage.Modules.Fove)

local signal = Fove.signal
local mount = Fove.mount
local new = Fove.new

local playerGui = Players.LocalPlayer:WaitForChild('PlayerGui')
local clicks, setClicks = signal(0)

local root = mount(playerGui, function()

	return new 'ScreenGui' {
		children = {
			new 'TextButton' {
				Size = UDim2.fromOffset(200, 50),
				Text = function() return `Clicks: {clicks()}` end,
				Activated = function() setClicks(clicks() + 1) end,
			},
		},
	}
end)
```

- `signal` returns a getter and a setter.
- A function on a property, such as `Text`, runs again when a signal it reads changes. Only that property is updated.
- A function on an event, such as `Activated`, is its handler.
- `mount` parents the returned instances to the target.

When the interface is no longer needed, destroy its root. This removes the instances and stops their updates:

```luau
root:destroy()
```

## UI Labs

`story` turns a component into a [UI Labs](https://github.com/PepeElToro41/ui-labs) story. Save it in a ModuleScript whose name ends in `.story`:

```luau
local ReplicatedStorage = game:GetService('ReplicatedStorage')

local Fove = require(ReplicatedStorage.Modules.Fove)

local story = Fove.story
local new = Fove.new

local function Button(controls: { [string]: any })

	return new 'TextButton' {
		Size = UDim2.fromOffset(200, 50),
		Text = controls.text,
		Visible = controls.visible,
	}
end

return story (Button) { text = "Buy", visible = true }
```

Each control reaches the component as a getter, so changing it in UI Labs updates the interface.

## Contributing with AI

`AGENTS.md` and the `fove-style` skill help contributors who use AI tools follow Fove's code style and conventions:

- [`AGENTS.md`](./AGENTS.md) describes the project's principles, structure and workflow.
- [`fove-style`](./.claude/skills/fove-style/SKILL.md) covers the code style, the behavior that changes must preserve, and how to write and run the tests.

Claude Code loads `AGENTS.md` automatically and offers the skill as `/fove-style`. With another tool, ask it to read both files before it changes any code.

## License

Fove is licensed under the [MIT License](./LICENSE).