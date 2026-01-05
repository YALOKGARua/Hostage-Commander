local HC = _G.HostageCommander
if not HC then
	return
end

local function _unit_pos(u)
	if not alive(u) then
		return nil
	end
	local mv = u:movement()
	if mv and mv.m_pos then
		return mv:m_pos()
	end
	return u:position()
end

local function _shield_factor(player_unit)
	local settings = HC._settings or {}
	local rad = tonumber(settings.shield_radius) or 800
	local rad_sq = rad * rad
	local max_red = tonumber(settings.shield_max_reduction) or 0.35
	if max_red <= 0 then
		return 0
	end
	local ppos = _unit_pos(player_unit)
	if not ppos then
		return 0
	end
	local enemy = managers and managers.enemy
	if not enemy or not enemy.all_civilians then
		return 0
	end
	local civs = enemy:all_civilians()
	if type(civs) ~= "table" then
		return 0
	end
	local count = 0
	for k, d in pairs(civs) do
		local e = HC._hostage_state and HC._hostage_state[k]
		if e and e.role == "shield" then
			local u = d and d.unit
			if alive(u) and u:brain() and u:brain().is_tied and u:brain():is_tied() then
				local upos = _unit_pos(u)
				if upos and mvector3.distance_sq(ppos, upos) <= rad_sq then
					count = count + 1
				end
			end
		end
	end
	if count <= 0 then
		return 0
	end
	local rep = tonumber(HC._reputation) or 50
	local quality = 0.55 + rep / 160
	local raw = (0.06 * count) * quality
	return math.clamp(raw, 0, max_red)
end

local _cache = setmetatable({}, { __mode = "k" })

local function _pre(self)
	_cache[self] = {
		h = self.get_real_health and self:get_real_health() or 0,
		a = self.get_real_armor and self:get_real_armor() or 0
	}
end

local function _post(self)
	local prev = _cache[self]
	_cache[self] = nil
	if not prev then
		return
	end
	local h = self.get_real_health and self:get_real_health() or 0
	local a = self.get_real_armor and self:get_real_armor() or 0
	local lost_h = math.max(0, prev.h - h)
	local lost_a = math.max(0, prev.a - a)
	local lost = lost_h + lost_a
	if lost <= 0 then
		return
	end
	local f = _shield_factor(self._unit)
	if f <= 0 then
		return
	end
	local restore = lost * f
	local restore_a = math.min(lost_a, restore)
	local restore_h = restore - restore_a
	if restore_a > 0 and self.restore_armor then
		pcall(function()
			self:restore_armor(restore_a)
		end)
	end
	if restore_h > 0 and self.restore_health then
		pcall(function()
			self:restore_health(restore_h, true, true)
		end)
	end
end

Hooks:PreHook(PlayerDamage, "damage_bullet", "HC_pd_pre_bullet", _pre)
Hooks:PostHook(PlayerDamage, "damage_bullet", "HC_pd_post_bullet", _post)

Hooks:PreHook(PlayerDamage, "damage_melee", "HC_pd_pre_melee", _pre)
Hooks:PostHook(PlayerDamage, "damage_melee", "HC_pd_post_melee", _post)

Hooks:PreHook(PlayerDamage, "damage_explosion", "HC_pd_pre_explosion", _pre)
Hooks:PostHook(PlayerDamage, "damage_explosion", "HC_pd_post_explosion", _post)

Hooks:PreHook(PlayerDamage, "damage_fire_hit", "HC_pd_pre_fire", _pre)
Hooks:PostHook(PlayerDamage, "damage_fire_hit", "HC_pd_post_fire", _post)