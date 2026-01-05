local HC = _G.HostageCommander
if not HC then
	return
end

local orig_get_best_hostage = TradeManager.get_best_hostage

Hooks:OverrideFunction(TradeManager, "get_best_hostage", function(self, pos, use_existing)
	if use_existing and self._hostage_to_trade then
		return self._hostage_to_trade
	end
	local enemy = managers and managers.enemy
	local st = managers and managers.groupai and managers.groupai:state()
	if not enemy or not st or not pos then
		return orig_get_best_hostage(self, pos, use_existing)
	end
	local civilians = enemy:all_civilians() or {}
	local all_enemies = enemy:all_enemies() or {}
	local all_hostages = st:all_hostages() or {}
	local trade_dist = tweak_data and tweak_data.group_ai and tweak_data.group_ai.optimal_trade_distance
	if not trade_dist then
		return orig_get_best_hostage(self, pos, use_existing)
	end
	local optimal = math.random(trade_dist[1], trade_dist[2])
	optimal = optimal * optimal
	local function policy_for_key(u_key)
		local e = HC._hostage_state and HC._hostage_state[u_key]
		return e and e.trade_policy or "normal"
	end
	local candidates = {}
	for _, h_key in ipairs(all_hostages) do
		local civ = civilians[h_key]
		if civ and civ.unit and civ.unit:character_damage() and civ.unit:character_damage():pickup() then
			civ = nil
		end
		local hostage = civ or all_enemies[h_key]
		if hostage then
			local pol = policy_for_key(h_key)
			table.insert(candidates, { hostage = hostage, is_civ = civ and true or false, policy = pol })
		end
	end
	if #candidates == 0 then
		return orig_get_best_hostage(self, pos, use_existing)
	end
	local priority = {}
	local normal = {}
	for _, c in ipairs(candidates) do
		if c.policy == "priority" then
			table.insert(priority, c)
		elseif c.policy ~= "protected" then
			table.insert(normal, c)
		end
	end
	local pool = (#priority > 0 and priority) or (#normal > 0 and normal) or candidates
	local best_hostage_d, best_hostage = nil, nil
	for _, c in ipairs(pool) do
		local h = c.hostage
		if h and h.m_pos then
			local d = math.abs(mvector3.distance_sq(h.m_pos, pos) - optimal)
			if c.is_civ then
				d = d * 0.5
			end
			if not best_hostage_d or d < best_hostage_d then
				best_hostage_d = d
				best_hostage = h
			end
		end
	end
	if best_hostage then
		best_hostage.initialized = false
		return best_hostage
	end
	return orig_get_best_hostage(self, pos, use_existing)
end)

Hooks:PostHook(TradeManager, "on_hostage_traded", "HC_on_hostage_traded", function(self, pos, rotation)
	if HC and HC.AddReputation then
		HC:AddReputation(-8)
	end
end)