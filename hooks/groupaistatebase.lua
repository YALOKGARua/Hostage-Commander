local HC = _G.HostageCommander
if not HC then
	return
end

Hooks:PostHook(GroupAIStateBase, "on_enemy_weapons_hot", "HC_on_enemy_weapons_hot", function(self, is_delayed_callback)
	if not HC._settings or not HC._settings.auto_stay_on_loud then
		return
	end
	if Network and Network.is_server and not Network:is_server() then
		return
	end
	if HC.CmdStayAll then
		HC:CmdStayAll(true)
	end
end)

Hooks:PostHook(GroupAIStateBase, "hostage_killed", "HC_hostage_killed", function(self, killer_unit)
	if not HC.AddReputation then
		return
	end
	local delta = -12
	if alive(killer_unit) and killer_unit:base() and killer_unit:base().is_local_player then
		delta = -20
	end
	HC:AddReputation(delta)
end)

Hooks:PostHook(GroupAIStateBase, "on_hostage_state", "HC_on_hostage_state", function(self, state, key, police, skip_announcement)
	if not HC.AddReputation then
		return
	end
	if not state then
		return
	end
	if Network and Network.is_server and not Network:is_server() then
		return
	end
	local delta = police and 3 or 2
	HC:AddReputation(delta)
end)