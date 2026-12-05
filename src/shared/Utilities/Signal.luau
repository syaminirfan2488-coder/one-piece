--[[
	Signal
	Lightweight in-process event. Handlers are called in connection order on a
	snapshot, so connecting/disconnecting inside a handler is safe.
]]

local Signal = {}
Signal.__index = Signal

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

function Signal.new()
	return setmetatable({ _entries = {} }, Signal)
end

function Signal:Connect(fn: (...any) -> ())
	local entries = self._entries
	local entry = { fn = fn, connected = true }
	table.insert(entries, entry)

	local connection = { Connected = true }
	function connection.Disconnect(c)
		if not c.Connected then
			return
		end
		c.Connected = false
		entry.connected = false
		local index = table.find(entries, entry)
		if index then
			table.remove(entries, index)
		end
	end
	return connection
end

function Signal:Once(fn: (...any) -> ())
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		fn(...)
	end)
	return connection
end

function Signal:Fire(...)
	for _, entry in table.clone(self._entries) do
		if entry.connected then
			task.spawn(entry.fn, ...)
		end
	end
end

function Signal:Wait()
	local thread = coroutine.running()
	self:Once(function(...)
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end

function Signal:DisconnectAll()
	for _, entry in self._entries do
		entry.connected = false
	end
	table.clear(self._entries)
end

return Signal
