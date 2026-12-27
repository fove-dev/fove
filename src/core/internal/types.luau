--!strict

export type Source = {
	subscribers: { Observer },
	positions: { number }, -- index of the edge inside each subscriber's dependencies
	lastRun: number,
	state: number, -- signals are always clean
	refresh: ((any) -> (boolean, unknown))?,
}

export type Observer = {
	dependencies: { Source },
	slots: { number }, -- index of the edge inside each dependency's subscribers
	cursor: number, -- dependencies confirmed by the current run
	run: number,
	state: number,
	order: number, -- zero for computeds, since only effects are scheduled
}

export type Owner = {
	disposables: { () -> () } | false,
	disposed: boolean,
}

export type Job = {
	order: number,
	flush: number,
	runs: number,
	update: (any, boolean) -> (boolean, unknown),
}

return {}