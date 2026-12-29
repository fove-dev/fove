--!strict

-- Tests that depend on native Roblox Instances. They are not discovered by `lute test`
-- Run from the Roblox Studio command bar: require(game.ReplicatedStorage.Modules.FoveTests)()

type Case = { name: string, run: () -> () }

local SUITES: { { Case } } = {
	require(`@self/mount`),
	require(`@self/new`),
	require(`@self/children`),
	require(`@self/show`),
	require(`@self/match`),
	require(`@self/each`),
	require(`@self/story`),
}

return function(): ()

	local passed = 0
	local failed = 0

	for _,suite in SUITES do
		for _,case in suite do

			local success, err = pcall(case.run)
			if success then passed += 1; continue end

			failed += 1
			warn(`Fove: FAIL {case.name}: {err}`)
		end
	end

	print(`Fove: Studio results: {passed} passed, {failed} failed of {passed + failed}`)
end