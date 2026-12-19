--!strict
-- Hearts (TAG-7, ITEMTAG_DESIGN_V2 §3.4): HUD heart layout. 1 heart = 10 HP, two stacked layers on the same 10 positions.
-- Red layer: always 10 hearts = HP 0..100. Orange layer on top: ceil((MaxHealth - 100) / 10) hearts, fill = HP - 100.
-- Layout is pure (no Instances). Bind feeds a player's Humanoid into a draw callback and cleans up on respawn.
-- Client only: reads Humanoid.Health / MaxHealth; the server MaxHealth calc (TAG-4) lives in EquipService.

local Hearts = {}

Hearts.HP_PER_HEART = 10
Hearts.POSITIONS = 10
Hearts.RED_MAX = 100

export type Layout = {
	red: { number },
	orange: { number },
	hp: number,
	maxHp: number,
}

local function finite(v: number, fallback: number): number
	if v ~= v or v == math.huge or v == -math.huge then
		return fallback
	end
	return v
end

local function cellFill(amount: number, index: number, capacity: number): number
	local inCell = math.clamp(amount - (index - 1) * Hearts.HP_PER_HEART, 0, capacity)
	return inCell / Hearts.HP_PER_HEART
end

function Hearts.Layout(hp: number, maxHp: number): Layout
	local maxV = math.max(0, finite(maxHp, Hearts.RED_MAX))
	local hpV = math.clamp(finite(hp, 0), 0, maxV)

	local red = table.create(Hearts.POSITIONS, 0)
	local redHp = math.min(hpV, Hearts.RED_MAX)
	for i = 1, Hearts.POSITIONS do
		red[i] = cellFill(redHp, i, Hearts.HP_PER_HEART)
	end

	local bonusMax = math.max(0, maxV - Hearts.RED_MAX)
	local count = math.min(Hearts.POSITIONS, math.ceil(bonusMax / Hearts.HP_PER_HEART))
	local orange = table.create(count, 0)
	local bonusHp = math.max(0, hpV - Hearts.RED_MAX)
	for i = 1, count do
		local capacity = math.min(Hearts.HP_PER_HEART, bonusMax - (i - 1) * Hearts.HP_PER_HEART)
		orange[i] = cellFill(bonusHp, i, capacity)
	end

	return { red = red, orange = orange, hp = hpV, maxHp = maxV }
end

function Hearts.Bind(player: Player, onLayout: (Layout) -> ()): () -> ()
	local charConns: { RBXScriptConnection } = {}

	local function dropCharacter()
		for _, c in charConns do
			c:Disconnect()
		end
		table.clear(charConns)
	end

	local function hookHumanoid(hum: Humanoid)
		local function push()
			onLayout(Hearts.Layout(hum.Health, hum.MaxHealth))
		end
		table.insert(charConns, hum.HealthChanged:Connect(push))
		table.insert(charConns, hum:GetPropertyChangedSignal("MaxHealth"):Connect(push))
		push()
	end

	local function onCharacter(char: Model)
		dropCharacter()
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			hookHumanoid(hum)
			return
		end
		local waitConn: RBXScriptConnection? = nil
		waitConn = char.ChildAdded:Connect(function(child)
			if child:IsA("Humanoid") then
				if waitConn then
					waitConn:Disconnect()
				end
				hookHumanoid(child)
			end
		end)
		if waitConn then
			table.insert(charConns, waitConn)
		end
	end

	local added = player.CharacterAdded:Connect(onCharacter)
	local removing = player.CharacterRemoving:Connect(dropCharacter)
	if player.Character then
		onCharacter(player.Character)
	end

	return function()
		added:Disconnect()
		removing:Disconnect()
		dropCharacter()
	end
end

return Hearts
