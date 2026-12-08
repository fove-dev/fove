--!strict

local test = require(`@std/test`)
local Fove = require(`../src`)

local signal = Fove.signal

test.case("signal stores its initial value", function(asserts)
	
	local value = signal(10)

	asserts.eq(value(), 10)
end)

test.case("signal updates its value", function(asserts)
	
	local value, setValue = signal(10)

	setValue(20)

	asserts.eq(value(), 20)
end)

test.case("signal supports booleans", function(asserts)
	
	local value, setValue = signal(false)

	asserts.eq(value(), false)
	setValue(true)

	asserts.eq(value(), true)
end)

test.case("signal supports tables", function(asserts)
	
	local initial = {
		name = "Fove",
	}

	local value, setValue = signal(initial)

	asserts.eq(value(), initial)

	local newValue = {
		name = "Fove 2",
	}

	setValue(newValue)

	asserts.eq(value(), newValue)
end)

test.case("signal supports optional values", function(asserts)
	
	type User = {
		name: string,
	}

	local user, setUser = signal(nil:: User?)

	asserts.eq(user(), nil)

	local estatic: User = {
		name = "Estatic",
	}

	setUser(estatic)

	asserts.eq(user(), estatic)

	setUser(nil)

	asserts.eq(user(), nil)
end)