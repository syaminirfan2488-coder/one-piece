--[[
	Pool
	Reuses instances instead of creating/destroying them every hit. The factory
	builds a new object when the pool is empty; reset() prepares a returned one.
]]

local Pool = {}
Pool.__index = Pool

function Pool.new<T>(factory: () -> T, reset: ((T) -> ())?, prewarm: number?)
	local self = setmetatable({
		_factory = factory,
		_reset = reset,
		_free = {},
	}, Pool)
	for _ = 1, prewarm or 0 do
		table.insert(self._free, factory())
	end
	return self
end

function Pool:Get()
	local item = table.remove(self._free)
	if item == nil then
		item = self._factory()
	end
	return item
end

function Pool:Release(item)
	if self._reset then
		self._reset(item)
	end
	table.insert(self._free, item)
end

return Pool
