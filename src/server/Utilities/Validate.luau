--[[
	Validate
	Type and range checks for anything that arrives from a client.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)

local Validate = {}

function Validate.string(value: any, maxLength: number?): boolean
	return type(value) == "string" and #value <= (maxLength or 64)
end

function Validate.table(value: any): boolean
	return type(value) == "table" and getmetatable(value) == nil
end

-- A direction must be a finite, roughly unit-length Vector3.
function Validate.direction(value: any): boolean
	if not ModelUtil.isFiniteVector(value) then
		return false
	end
	local magnitude = value.Magnitude
	return magnitude > 0.5 and magnitude < 1.5
end

-- Read an optional direction from a payload table safely.
function Validate.optionalDirection(payload: any, key: string): Vector3?
	if not Validate.table(payload) then
		return nil
	end
	local value = rawget(payload, key)
	if Validate.direction(value) then
		return value.Unit
	end
	return nil
end

return Validate
