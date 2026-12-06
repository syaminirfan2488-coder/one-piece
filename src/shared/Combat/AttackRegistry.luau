--[[
	AttackRegistry
	One lookup for every attack definition in the game: player attacks
	(CombatConfig), and boss attacks (BossConfig). Server hit resolution and
	client presentation both look attacks up here, so a new attack source
	plugs in without touching combat code. Duplicate ids are a load error.
]]

local BossConfig = require(script.Parent.Parent.Config.BossConfig)
local CombatConfig = require(script.Parent.Parent.Config.CombatConfig)
local Types = require(script.Parent.Parent.Types)

local AttackRegistry = {}

local attacks: { [string]: Types.AttackData } = {}

local function register(source: string, definitions: { [string]: any })
	for id, data in definitions do
		assert(attacks[id] == nil, `[AttackRegistry] duplicate attack id "{id}" from {source}`)
		attacks[id] = data
	end
end

register("CombatConfig", CombatConfig.Attacks)
register("BossConfig", BossConfig.Attacks)

function AttackRegistry.get(attackId: string): Types.AttackData?
	return attacks[attackId]
end

function AttackRegistry.all(): { [string]: Types.AttackData }
	return attacks
end

return AttackRegistry
