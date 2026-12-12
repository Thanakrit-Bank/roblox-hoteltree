--!strict
-- WeaponDefs (TAG-1, 11 Dec 2026) — shared, data only. Per-copy weapons (save: Weapons[uid] = { d = id, l = level }).
-- Design: out/combat_concept_20261210/ITEMTAG_DESIGN_V2_souta.md §5.3, §6.
-- upgrade.maxLevel = 1 until card UPG-1 (level per copy + model by level).
local WeaponDefs = {}

export type WeaponDef = {
	id: string,
	name: string,
	tags: { string },
	effect: string,
	stats: { damage: number, cooldown: number, health: number? },
	look: string,
	upgrade: { maxLevel: number, lookByLevel: { [number]: string }? },
}

WeaponDefs.List = {
	{ id = "MintSword", name = "Mint Sword",
	  tags = { "MainHand", "Upgradable" }, effect = "attack",
	  stats = { damage = 10, cooldown = 0.5 },
	  look = "MintSword", upgrade = { maxLevel = 1 } },

	{ id = "Hammer", name = "Hammer",
	  tags = { "MainHand", "TwoHanded", "Upgradable" }, effect = "attack",
	  stats = { damage = 25, cooldown = 1.2 },
	  look = "Hammer", upgrade = { maxLevel = 1 } },
} :: { WeaponDef }

WeaponDefs.ById = {} :: { [string]: WeaponDef }
for _, d in ipairs(WeaponDefs.List) do WeaponDefs.ById[d.id] = d end

function WeaponDefs.Get(id: string): WeaponDef?
	return WeaponDefs.ById[id]
end

return WeaponDefs
