_G.HostageCommander = _G.HostageCommander or {}

local HC = _G.HostageCommander

HC._id = HC._id or "HostageCommander"
HC._version = HC._version or "1.0.0"
HC._data_path = HC._data_path or (SavePath and (SavePath .. "hostage_commander.json") or nil)

local function _log(msg)
	msg = "[HostageCommander] " .. tostring(msg)
	if _G.log then
		_G.log(msg)
	elseif Application and Application.debug then
		Application:debug(msg)
	end
end

HC._settings = HC._settings or {
	auto_stay_on_loud = true,
	auto_follow_in_stealth = false,
	auto_deploy_when_idle = false,
	auto_assign_roles = true,
	role_contours = true,
	target_contours = true,
	target_hud = true,
	debug = false,
	notify = true,
	formation_radius = 220,
	formation_spacing = 140,
	idle_seconds = 3.5,
	scout_distance = 1200,
	lookout_mark_radius = 1200,
	lookout_mark_duration = 3.5,
	lookout_ping_cooldown = 6,
	medic_radius = 650,
	medic_heal_per_second = 0.35,
	hacker_mark_radius = 2600,
	hacker_mark_duration = 6,
	hacker_mark_cooldown = 18,
	shield_radius = 800,
	shield_max_reduction = 0.35,
	distract_cooldown = 12
}

HC._runtime = HC._runtime or {
	last_hint_t = 0,
	last_menu_t = 0,
	last_update_t = 0,
	last_hostage_scan_t = 0,
	last_target_t = 0,
	active_squad = 0,
	idle_t = 0,
	last_player_pos = nil,
	last_auto_cmd_t = 0,
	target_key = nil,
	target_unit = nil
}

HC._runtime.debug_events = HC._runtime.debug_events or {}
HC._debug_path = HC._debug_path or (SavePath and (SavePath .. "hostage_commander_debug.txt") or nil)

HC._reputation = tonumber(HC._reputation) or 50

HC._hostage_state = HC._hostage_state or {}
HC._marks = HC._marks or { cameras = {}, enemies = {} }
HC._ui = HC._ui or {}
HC._safe_spot = HC._safe_spot or nil
HC._role_order = HC._role_order or { "none", "medic", "lookout", "hacker", "shield", "distractor" }
HC._trade_policy_order = HC._trade_policy_order or { "normal", "protected", "priority" }

local function _time()
	local tm = TimerManager and TimerManager:game()
	if tm then
		return tm:time()
	end
	if Application then
		return Application:time()
	end
	return os.time()
end

local function _clamp(n, a, b)
	if n < a then
		return a
	end
	if n > b then
		return b
	end
	return n
end

function HC:_dbg(msg)
	if not (self._settings and self._settings.debug) then
		return
	end
	self._runtime.debug_events = self._runtime.debug_events or {}
	local line = string.format("[%.2f] %s", _time(), tostring(msg))
	table.insert(self._runtime.debug_events, line)
	if #self._runtime.debug_events > 200 then
		table.remove(self._runtime.debug_events, 1)
	end
	_log("DBG " .. line)
end

function HC:ToggleDebug()
	self._settings.debug = not self._settings.debug
	self:Save()
	self:_hint("Hostage Commander: debug = " .. tostring(self._settings.debug), true)
end

function HC:_role_color(role, squad)
	local s = tonumber(squad) or 1
	local tint = s == 2 and 0.92 or 1
	if role == "medic" then
		return Vector3(0.18 * tint, 1, 0.24 * tint)
	end
	if role == "lookout" then
		return Vector3(1, 0.88 * tint, 0.18 * tint)
	end
	if role == "hacker" then
		return Vector3(0.22 * tint, 0.78 * tint, 1)
	end
	if role == "shield" then
		return Vector3(0.82 * tint, 0.22 * tint, 1)
	end
	if role == "distractor" then
		return Vector3(1, 0.52 * tint, 0.18 * tint)
	end
	return nil
end

function HC:ToggleRoleContours()
	self._settings.role_contours = not self._settings.role_contours
	self:Save()
	self:_hint("Hostage Commander: role contours = " .. tostring(self._settings.role_contours), true)
end

function HC:ToggleTargetContours()
	self._settings.target_contours = not self._settings.target_contours
	self:Save()
	if not self._settings.target_contours then
		self:_clear_target_contour(self._runtime.target_unit)
	end
	self:_hint("Hostage Commander: target contours = " .. tostring(self._settings.target_contours), true)
end

function HC:ToggleTargetHUD()
	self._settings.target_hud = not self._settings.target_hud
	self:Save()
	if not self._settings.target_hud then
		self:_set_target_hud(nil)
	end
	self:_hint("Hostage Commander: target hud = " .. tostring(self._settings.target_hud), true)
end

function HC:DumpDiagnostics()
	local lines = {}
	local function add(v)
		table.insert(lines, tostring(v))
	end
	add("HostageCommander diagnostics")
	add("version: " .. tostring(self._version))
	add("time: " .. tostring(os and os.date and os.date() or os.time()))
	add("is_server: " .. tostring(self:_is_server()))
	add("whisper_mode: " .. tostring(self:_whisper_mode()))
	add("enemy_weapons_hot: " .. tostring(self:_enemy_weapons_hot()))
	add("active_squad: " .. tostring(self._runtime and self._runtime.active_squad))
	add("settings:")
	for k, v in pairs(self._settings or {}) do
		add("  - " .. tostring(k) .. " = " .. tostring(v))
	end

	local st = self:_groupai_state()
	local keys = st and st.all_hostages and st:all_hostages() or {}
	local enemy = managers and managers.enemy
	local civs = enemy and enemy.all_civilians and enemy:all_civilians() or nil
	local cops = enemy and enemy.all_enemies and enemy:all_enemies() or nil
	add("hostages (groupai): " .. tostring(type(keys) == "table" and #keys or 0))
	if type(keys) == "table" then
		for i, h_key in ipairs(keys) do
			local unit = self:_hostage_unit_from_key(h_key, civs, cops)
			local alive_u = alive(unit)
			local is_civ = civs and civs[h_key] and true or false
			local kind = is_civ and "civilian" or "cop"
			local tied = alive_u and self:_is_tied_hostage_unit(unit) or false
			local brain = alive_u and unit:brain() or nil
			local obj = brain and brain.objective and brain:objective() or nil
			local obj_type = obj and obj.type or "nil"
			local e = alive_u and self._hostage_state and self._hostage_state[h_key] or nil
			add(string.format("  [%d] key=%s kind=%s alive=%s tied=%s role=%s squad=%s trade=%s obj=%s", i, tostring(h_key), kind, tostring(alive_u), tostring(tied), tostring(e and e.role), tostring(e and e.squad), tostring(e and e.trade_policy), tostring(obj_type)))
		end
	end

	local tgt = self:_interaction_target_unit()
	add("interaction_target: " .. tostring(alive(tgt) and (tgt:name() or tgt:key()) or "nil"))
	add("runtime_target_key: " .. tostring(self._runtime and self._runtime.target_key))
	add("debug_events (last " .. tostring(math.min(60, #(self._runtime.debug_events or {}))) .. "):")
	local ev = self._runtime.debug_events or {}
	for i = math.max(1, #ev - 59), #ev do
		add("  " .. tostring(ev[i]))
	end

	local path = self._debug_path
	if not path then
		self:_hint("Hostage Commander: no SavePath for diagnostics", true)
		_log("DumpDiagnostics failed: no SavePath")
		return
	end
	local ok = self:_write_file(path, table.concat(lines, "\n"))
	if ok then
		self:_hint("Hostage Commander: wrote diagnostics to saves/hostage_commander_debug.txt", true)
		_log("DumpDiagnostics wrote " .. tostring(path))
	else
		self:_hint("Hostage Commander: failed to write diagnostics", true)
		_log("DumpDiagnostics failed to write " .. tostring(path))
	end
end

function HC:_hud_script()
	local mh = managers and managers.hud
	if not mh or not mh.script then
		return nil
	end
	local pb = PlayerBase
	local hud = pb and pb.PLAYER_INFO_HUD_PD2 and mh:script(pb.PLAYER_INFO_HUD_PD2) or nil
	if hud and hud.panel then
		return hud
	end
	hud = pb and pb.PLAYER_HUD and mh:script(pb.PLAYER_HUD) or nil
	if hud and hud.panel then
		return hud
	end
	return nil
end

function HC:_ensure_target_label()
	local hud = self:_hud_script()
	if not hud or not hud.panel or not hud.panel.child then
		return nil
	end
	local panel = hud.panel
	local name = "hc_target_label"
	local label = panel:child(name)
	if not label then
		local hud_tweak = tweak_data and tweak_data.hud
		local font = (hud_tweak and hud_tweak.small_font) or (hud_tweak and hud_tweak.medium_font) or "fonts/font_medium_mf"
		local size = (hud_tweak and hud_tweak.small_font_size) or (hud_tweak and hud_tweak.default_font_size) or 18
		label = panel:text({
			name = name,
			text = "",
			font = font,
			font_size = size,
			color = Color.white,
			align = "center",
			vertical = "center",
			layer = 40,
			w = 512,
			h = 24,
			visible = false
		})
	end
	self._ui.target_label = label
	return label, panel
end

function HC:_set_target_hud(unit)
	local label, panel = self:_ensure_target_label()
	if not label then
		return
	end
	if not self._settings.target_hud then
		label:set_visible(false)
		return
	end
	if not alive(unit) then
		label:set_text("")
		label:set_visible(false)
		return
	end
	local txt, color = self:_target_brief(unit)
	if not txt or txt == "" then
		label:set_text("")
		label:set_visible(false)
		return
	end
	label:set_text(txt)
	if color then
		label:set_color(color)
	else
		label:set_color(Color.white)
	end
	label:set_center(panel:center_x(), panel:center_y() + 90)
	label:set_visible(true)
end

function HC:_hostage_unit_from_key(u_key, civs, cops)
	local unit = nil
	if civs and civs[u_key] and alive(civs[u_key].unit) then
		unit = civs[u_key].unit
	elseif cops and cops[u_key] and alive(cops[u_key].unit) then
		unit = cops[u_key].unit
	end
	return unit
end

function HC:_update_role_contours(t)
	if not ContourExt or not ContourExt._types or not ContourExt._types.hc_role then
		return
	end
	local enemy = managers and managers.enemy
	local civs = enemy and enemy.all_civilians and enemy:all_civilians() or nil
	local cops = enemy and enemy.all_enemies and enemy:all_enemies() or nil
	local enabled = not not self._settings.role_contours
	for u_key, e in pairs(self._hostage_state) do
		local unit = self:_hostage_unit_from_key(u_key, civs, cops)
		if alive(unit) and unit:contour() then
			local role = e.role
			local wanted = enabled and role and role ~= "none"
			if wanted then
				local c = self:_role_color(role, e.squad)
				if c then
					if e._hc_role_last ~= role or e._hc_role_squad ~= e.squad then
						unit:contour():add("hc_role", false, nil, c)
						e._hc_role_last = role
						e._hc_role_squad = e.squad
						e._hc_role_on = true
					end
				end
			elseif e._hc_role_on then
				unit:contour():remove("hc_role", false)
				e._hc_role_on = nil
				e._hc_role_last = nil
				e._hc_role_squad = nil
			end
		end
	end
end

local function _safe_json_decode(raw)
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	if not json or not json.decode then
		return nil
	end
	local ok, data = pcall(json.decode, raw)
	if not ok then
		return nil
	end
	return data
end

local function _safe_json_encode(tbl)
	if not json or not json.encode then
		return nil
	end
	local ok, raw = pcall(json.encode, tbl)
	if not ok then
		return nil
	end
	return raw
end

function HC:_read_file(path)
	if type(path) ~= "string" or path == "" then
		return nil
	end
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local raw = f:read("*all")
	f:close()
	return raw
end

function HC:_write_file(path, raw)
	if type(path) ~= "string" or path == "" then
		return false
	end
	local f = io.open(path, "w+")
	if not f then
		return false
	end
	f:write(raw or "")
	f:close()
	return true
end

function HC:Load()
	if not self._data_path then
		return
	end
	local raw = self:_read_file(self._data_path)
	local data = _safe_json_decode(raw)
	if type(data) ~= "table" then
		return
	end
	if type(data.settings) == "table" then
		for k, v in pairs(data.settings) do
			self._settings[k] = v
		end
	end
	if data.reputation ~= nil then
		self._reputation = tonumber(data.reputation) or self._reputation
	end
end

function HC:Save()
	if not self._data_path then
		return
	end
	local payload = {
		version = self._version,
		updated_at = os.time(),
		reputation = self._reputation,
		settings = self._settings
	}
	local raw = _safe_json_encode(payload)
	if not raw then
		return
	end
	self:_write_file(self._data_path, raw)
end

function HC:_ensure_default_keybind()
	local keybinds = BLT and BLT.Keybinds
	if not keybinds or not keybinds.get_keybind then
		return
	end
	local defaults = {
		{ id = "hostage_commander_menu", key = "h" },
		{ id = "hostage_commander_cycle_role", key = "k" },
		{ id = "hostage_commander_cycle_squad", key = "l" },
		{ id = "hostage_commander_cycle_trade_policy", key = "p" }
	}
	for _, d in ipairs(defaults) do
		local kb = keybinds:get_keybind(d.id)
		if kb and kb.HasKey and kb.SetKey and not kb:HasKey() then
			kb:SetKey(d.key)
		end
	end
end

function HC:_hint(text, force)
	if not self._settings.notify then
		return
	end
	if not text or text == "" then
		return
	end
	local t = _time()
	if not force and t < (self._runtime.last_hint_t + 0.4) then
		return
	end
	self._runtime.last_hint_t = t
	if managers and managers.hud and managers.hud.show_hint then
		managers.hud:show_hint({ text = tostring(text) })
	end
end

function HC:_local_player()
	local pm = managers and managers.player
	if not pm then
		return nil
	end
	local u = pm:player_unit()
	if alive(u) then
		return u
	end
	return nil
end

function HC:_is_server()
	if Network and Network.is_server then
		return Network:is_server()
	end
	return true
end

function HC:_require_server()
	if self:_is_server() then
		return true
	end
	self:_hint("Hostage Commander: host only", true)
	return false
end

function HC:_groupai_state()
	return managers and managers.groupai and managers.groupai:state() or nil
end

function HC:_whisper_mode()
	local st = self:_groupai_state()
	return st and st.whisper_mode and st:whisper_mode() or false
end

function HC:_enemy_weapons_hot()
	local st = self:_groupai_state()
	return st and st.enemy_weapons_hot and st:enemy_weapons_hot() or false
end

function HC:_nav_seg_from_pos(pos)
	local nav = managers and managers.navigation
	if not nav or not nav.get_nav_seg_from_pos then
		return nil
	end
	return nav:get_nav_seg_from_pos(pos, true)
end

function HC:_interaction_target_unit()
	local im = managers and managers.interaction
	if not im or not im.active_unit then
		return nil
	end
	local u = im:active_unit()
	return alive(u) and u or nil
end

function HC:_is_tied_hostage_unit(unit)
	if not alive(unit) then
		return false
	end
	local brain = unit:brain()
	return brain and brain.is_tied and brain:is_tied() or false
end

function HC:_is_hostage_key(u_key)
	if not u_key then
		return false
	end
	local cache = self._runtime and self._runtime.hostage_keys
	if cache and cache[u_key] then
		return true
	end
	local st = self:_groupai_state()
	local keys = st and st.all_hostages and st:all_hostages() or nil
	if type(keys) ~= "table" then
		return false
	end
	for _, k in ipairs(keys) do
		if k == u_key then
			return true
		end
	end
	return false
end

function HC:_is_any_hostage_unit(unit)
	return alive(unit) and self:_is_hostage_key(unit:key()) or false
end

function HC:_target_trade_hostage()
	local u = self:_interaction_target_unit()
	if self:_is_any_hostage_unit(u) then
		return u
	end
	return nil
end

function HC:_target_brief(unit)
	if not alive(unit) then
		return nil
	end
	local e = self:_hostage_entry(unit)
	local squad = tonumber(e and e.squad) or 1
	local role = e and e.role or "none"
	local trade = e and e.trade_policy or "normal"
	local kind = e and e.kind
	if not kind then
		local enemy = managers and managers.enemy
		local civs = enemy and enemy.all_civilians and enemy:all_civilians() or nil
		kind = civs and civs[unit:key()] and "civilian" or "cop"
	end
	local parts = {}
	if kind == "cop" then
		table.insert(parts, "COP")
	end
	table.insert(parts, "S" .. tostring(squad))
	if kind == "civilian" and role and role ~= "none" then
		table.insert(parts, string.upper(tostring(role)))
	end
	if trade and trade ~= "normal" then
		table.insert(parts, "TRADE " .. string.upper(tostring(trade)))
	end
	local txt = table.concat(parts, " | ")
	local vec = self:_role_color(role, squad)
	local color = nil
	if vec then
		color = Color(1, vec.x, vec.y, vec.z)
	elseif kind == "cop" then
		color = Color(1, 1, 0.65, 0.65)
	end
	return txt, color
end

function HC:_is_trade_interactable(unit)
	if not alive(unit) then
		return false
	end
	local it = unit.interaction and unit:interaction() or nil
	if not it then
		return false
	end
	local td = it._tweak_data
	if type(td) == "string" then
		return td == "hostage_trade"
	end
	td = it.tweak_data
	if type(td) == "string" then
		return td == "hostage_trade"
	end
	return false
end

function HC:_clear_target_contour(unit)
	if alive(unit) and unit.contour and unit:contour() then
		pcall(function()
			unit:contour():remove("hc_target", false)
		end)
	end
end

function HC:_apply_target_contour(unit)
	if not alive(unit) or not unit.contour or not unit:contour() then
		return
	end
	if not self._settings.target_contours then
		self:_clear_target_contour(unit)
		return
	end
	if not ContourExt or not ContourExt._types or not ContourExt._types.hc_target then
		return
	end
	if self:_is_trade_interactable(unit) then
		self:_clear_target_contour(unit)
		return
	end
	local e = self:_hostage_entry(unit)
	local base = e and self:_role_color(e.role, e.squad)
	if not base then
		base = (e and e.kind == "cop") and Vector3(1, 0.35, 0.35) or Vector3(1, 0.5, 0)
	end
	local boost = 0.22
	local c = Vector3(_clamp(base.x + boost, 0, 1), _clamp(base.y + boost, 0, 1), _clamp(base.z + boost, 0, 1))
	unit:contour():add("hc_target", false, nil, c)
end

function HC:_update_target_feedback(t)
	t = t or _time()
	if t < (self._runtime.last_target_t or 0) + 0.08 then
		return
	end
	self._runtime.last_target_t = t
	local unit = self:_target_trade_hostage()
	local key = alive(unit) and unit:key() or nil
	local prev_key = self._runtime.target_key
	if key ~= prev_key then
		self:_clear_target_contour(self._runtime.target_unit)
		self._runtime.target_key = key
		self._runtime.target_unit = unit
		self:_set_target_hud(unit)
	else
		if self._settings.target_hud then
			self:_set_target_hud(unit)
		end
	end
	if alive(unit) then
		self:_apply_target_contour(unit)
	end
end

function HC:_hostage_entry(unit)
	if not alive(unit) then
		return nil
	end
	local k = unit:key()
	local e = self._hostage_state[k]
	if e then
		return e
	end
	e = {
		role = "none",
		squad = 1,
		trade_policy = "normal",
		auto_assigned = false,
		last_cmd_t = 0,
		last_role_t = 0,
		last_ping_t = 0,
		last_hack_t = 0,
		last_distract_t = 0
	}
	self._hostage_state[k] = e
	return e
end

function HC:_cycle_value(order, current)
	local idx = 0
	for i, v in ipairs(order) do
		if v == current then
			idx = i
			break
		end
	end
	idx = idx % #order + 1
	return order[idx]
end

function HC:_civilian_hostages_sorted()
	local out = {}
	local enemy = managers and managers.enemy
	if not enemy or not enemy.all_civilians then
		return out
	end
	local civs = enemy:all_civilians()
	if type(civs) ~= "table" then
		return out
	end
	for _, data in pairs(civs) do
		local unit = data and data.unit
		if alive(unit) then
			local brain = unit:brain()
			if brain and brain.is_tied and brain:is_tied() then
				table.insert(out, unit)
				self:_hostage_entry(unit)
			end
		end
	end
	local pl = self:_local_player()
	if alive(pl) and pl.movement then
		local ppos = pl:movement():m_pos()
		table.sort(out, function(a, b)
			return mvector3.distance_sq(ppos, a:movement():m_pos()) < mvector3.distance_sq(ppos, b:movement():m_pos())
		end)
	end
	return out
end

function HC:_clear_follow_state(unit)
	local st = managers and managers.groupai and managers.groupai:state()
	if st and st.on_hostage_follow then
		pcall(function()
			st:on_hostage_follow(nil, unit, false)
		end)
	end
	local brain = unit and unit:brain()
	if brain and brain._clear_follow_hostage_contour then
		pcall(function()
			brain:_clear_follow_hostage_contour()
		end)
	end
end

function HC:_rep()
	return tonumber(self._reputation) or 50
end

function HC:_compliance_chance(entry)
	local rep = self:_rep()
	local base = 0.55 + rep / 140
	if entry and entry.role == "distractor" then
		base = base + 0.05
	elseif entry and entry.role == "shield" then
		base = base + 0.02
	end
	return _clamp(base, 0.25, 0.98)
end

function HC:_command_delay(entry)
	local rep = self:_rep()
	local inertia = (100 - rep) / 100
	local jitter = 0.02 + math.random() * 0.14
	local role_bias = 0
	if entry and entry.role == "lookout" then
		role_bias = -0.03
	elseif entry and entry.role == "medic" then
		role_bias = -0.02
	end
	return _clamp(0.05 + inertia * 0.55 + jitter + role_bias, 0.02, 1.2)
end

function HC:_queue(id, delay, fn)
	if DelayedCalls and DelayedCalls.Add then
		DelayedCalls:Add(id, delay, fn)
	else
		fn()
	end
end

function HC:_cmd_cooldown_ok(entry, t)
	entry.last_cmd_t = entry.last_cmd_t or 0
	return t > entry.last_cmd_t + 0.12
end

function HC:_issue(unit, tag, fn)
	if not alive(unit) then
		self:_dbg("issue " .. tostring(tag) .. " fail: unit not alive")
		return false
	end
	local entry = self:_hostage_entry(unit)
	local t = _time()
	if not self:_cmd_cooldown_ok(entry, t) then
		self:_dbg("issue " .. tostring(tag) .. " fail: cooldown")
		return false
	end
	entry.last_cmd_t = t
	local chance = self:_compliance_chance(entry)
	if math.random() > chance then
		self:_dbg("issue " .. tostring(tag) .. " fail: rng (chance=" .. tostring(chance) .. ")")
		return false
	end
	local delay = self:_command_delay(entry)
	local id = self._id .. ":" .. tostring(tag) .. ":" .. tostring(unit:key())
	self:_dbg("issue " .. tostring(tag) .. " ok: delay=" .. tostring(delay))
	self:_queue(id, delay, fn)
	return true
end

function HC:_issue_with_extra_delay(unit, tag, extra_delay, fn)
	if not alive(unit) then
		self:_dbg("issue " .. tostring(tag) .. " fail: unit not alive")
		return false
	end
	local entry = self:_hostage_entry(unit)
	local t = _time()
	if not self:_cmd_cooldown_ok(entry, t) then
		self:_dbg("issue " .. tostring(tag) .. " fail: cooldown")
		return false
	end
	entry.last_cmd_t = t
	local chance = self:_compliance_chance(entry)
	if math.random() > chance then
		self:_dbg("issue " .. tostring(tag) .. " fail: rng (chance=" .. tostring(chance) .. ")")
		return false
	end
	local delay = self:_command_delay(entry) + (extra_delay or 0)
	local id = self._id .. ":" .. tostring(tag) .. ":" .. tostring(unit:key())
	self:_dbg("issue " .. tostring(tag) .. " ok: delay=" .. tostring(delay))
	self:_queue(id, delay, fn)
	return true
end

function HC:_apply_follow(follower, follow_unit, owner_unit)
	if not alive(follower) or not alive(follow_unit) then
		return false
	end
	local brain = follower:brain()
	local mov = follower:movement()
	if not brain or not mov or not brain.is_tied or not brain:is_tied() then
		return false
	end
	local fmov = follow_unit:movement()
	local ftrk = fmov and fmov.nav_tracker and fmov:nav_tracker()
	local nav_seg = ftrk and ftrk.nav_segment and ftrk:nav_segment()
	if not nav_seg then
		return false
	end
	self:_clear_follow_state(follower)
	if follower:anim_data() and follower:anim_data().drop and mov.action_request then
		pcall(function()
			mov:action_request({
				clamp_to_graph = true,
				variant = "stand_tied",
				body_part = 1,
				type = "act"
			})
		end)
	end
	if mov.set_stance then
		pcall(function()
			mov:set_stance("cbt", nil, true)
		end)
	end
	local obj = {
		interrupt_health = 0,
		distance = 30625,
		type = "follow",
		lose_track_dis = 4000000,
		stance = "cbt",
		interrupt_dis = 0,
		follow_unit = follow_unit,
		nav_seg = nav_seg,
		forced = true,
		fail_clbk = callback(brain, brain, "on_hostage_follow_objective_failed")
	}
	pcall(function()
		brain:set_objective(obj)
	end)
	local inter = follower:interaction()
	if inter and inter.set_tweak_data and inter.set_active then
		pcall(function()
			inter:set_tweak_data("hostage_stay")
			inter:set_active(true, true)
		end)
	end
	local contour = follower:contour()
	if contour and contour.add then
		pcall(function()
			brain._following_hostage_contour_id = contour:add("friendly", true)
		end)
	end
	local st = managers and managers.groupai and managers.groupai:state()
	if st and st.on_hostage_follow then
		pcall(function()
			st:on_hostage_follow(owner_unit or follow_unit, follower, true)
		end)
	end
	return true
end

function HC:_apply_stay(unit, owner_unit)
	if not alive(unit) then
		return false
	end
	local brain = unit:brain()
	local mov = unit:movement()
	if not brain or not mov or not brain.is_tied or not brain:is_tied() then
		return false
	end
	self:_clear_follow_state(unit)
	local obj = {
		amount = 1,
		type = "surrender",
		aggressor_unit = owner_unit
	}
	pcall(function()
		brain:set_objective(obj)
	end)
	if mov.set_stance then
		pcall(function()
			mov:set_stance("hos", nil, true)
		end)
	end
	if unit:anim_data() and unit:anim_data().stand and mov.action_request then
		pcall(function()
			mov:action_request({
				clamp_to_graph = true,
				variant = "drop",
				body_part = 1,
				type = "act"
			})
		end)
	end
	local inter = unit:interaction()
	if inter and inter.set_tweak_data and inter.set_active then
		pcall(function()
			inter:set_tweak_data("hostage_move")
			inter:set_active(true, true)
		end)
	end
	return true
end

function HC:_apply_release(unit, owner_unit)
	if not alive(unit) then
		return false
	end
	local brain = unit:brain()
	if not brain or not brain.on_hostage_move_interaction then
		return false
	end
	pcall(function()
		brain:on_hostage_move_interaction(owner_unit, "release")
	end)
	return true
end

function HC:_apply_move_to(unit, pos, owner_unit, opts)
	opts = opts or {}
	if not alive(unit) or not self:_is_tied_hostage_unit(unit) then
		return false
	end
	if not pos then
		return false
	end
	local nav_seg = self:_nav_seg_from_pos(pos)
	if not nav_seg then
		return false
	end
	local brain = unit:brain()
	local mov = unit:movement()
	if not brain or not mov or not brain.set_objective then
		return false
	end
	self:_clear_follow_state(unit)
	if unit:anim_data() and unit:anim_data().drop and mov.action_request then
		pcall(function()
			mov:action_request({
				clamp_to_graph = true,
				variant = "stand_tied",
				body_part = 1,
				type = "act"
			})
		end)
	end
	if mov.set_stance then
		pcall(function()
			mov:set_stance("cbt", nil, true)
		end)
	end
	local objective = {
		type = "hc_move",
		nav_seg = nav_seg,
		pos = mvector3.copy(pos),
		stance = "cbt",
		haste = opts.haste or "walk",
		forced = true,
		interrupt_dis = 0,
		interrupt_health = 0
	}
	if opts.complete_clbk then
		objective.complete_clbk = opts.complete_clbk
	end
	if opts.fail_clbk then
		objective.fail_clbk = opts.fail_clbk
	end
	pcall(function()
		brain:set_objective(objective)
	end)
	local inter = unit:interaction()
	if inter and inter.set_active then
		pcall(function()
			inter:set_active(false, true)
		end)
	end
	return true
end

function HC:_filter_hostages_by_squad(hostages, squad)
	if squad == 0 then
		return hostages
	end
	local out = {}
	for _, u in ipairs(hostages) do
		local e = self:_hostage_entry(u)
		if (e and e.squad or 1) == squad then
			table.insert(out, u)
		end
	end
	return out
end

function HC:_with_hostages(fn, opts)
	opts = opts or {}
	if not self:_require_server() then
		return
	end
	local hostages = self:_civilian_hostages_sorted()
	if #hostages == 0 then
		self:_hint("Hostage Commander: no tied hostages")
		return
	end
	local squad = opts.squad
	if squad == nil then
		squad = self._runtime.active_squad or 0
	end
	hostages = self:_filter_hostages_by_squad(hostages, squad)
	if #hostages == 0 then
		self:_hint("Hostage Commander: no hostages for squad")
		return
	end
	fn(hostages, squad)
end

function HC:CmdFollowAll(opts)
	self:_with_hostages(function(hostages)
		local pl = self:_local_player()
		if not alive(pl) then
			return
		end
		local n, skipped = 0, 0
		for _, u in ipairs(hostages) do
			local unit = u
			local ok = self:_issue(unit, "follow", function()
				self:_apply_follow(unit, pl, pl)
			end)
			if ok then
				n = n + 1
			else
				skipped = skipped + 1
			end
		end
		self:_hint("Hostage Commander: follow x" .. tostring(n) .. (skipped > 0 and (" (ignored " .. tostring(skipped) .. ")") or ""), true)
	end, opts)
end

function HC:CmdStayAll(silent, opts)
	self:_with_hostages(function(hostages)
		local pl = self:_local_player()
		if not alive(pl) then
			return
		end
		local n, skipped = 0, 0
		for _, u in ipairs(hostages) do
			local unit = u
			local ok = self:_issue(unit, "stay", function()
				self:_apply_stay(unit, pl)
			end)
			if ok then
				n = n + 1
			else
				skipped = skipped + 1
			end
		end
		if not silent then
			self:_hint("Hostage Commander: stay x" .. tostring(n) .. (skipped > 0 and (" (ignored " .. tostring(skipped) .. ")") or ""), true)
		end
	end, opts)
end

function HC:CmdColumnFormation(opts)
	self:_with_hostages(function(hostages)
		local pl = self:_local_player()
		if not alive(pl) then
			return
		end
		local n, skipped = 0, 0
		local leader = pl
		local extra = 0
		for _, u in ipairs(hostages) do
			local unit = u
			local follow_target = leader
			local ok = self:_issue_with_extra_delay(unit, "column", extra, function()
				self:_apply_follow(unit, follow_target, pl)
			end)
			if ok then
				leader = unit
				n = n + 1
				extra = extra + 0.05
			else
				skipped = skipped + 1
			end
		end
		self:_hint("Hostage Commander: column x" .. tostring(n) .. (skipped > 0 and (" (ignored " .. tostring(skipped) .. ")") or ""), true)
	end, opts)
end

function HC:CmdReleaseAll(opts)
	self:_with_hostages(function(hostages)
		local pl = self:_local_player()
		if not alive(pl) then
			return
		end
		local n, skipped = 0, 0
		for _, u in ipairs(hostages) do
			local unit = u
			local ok = self:_issue(unit, "release", function()
				self:_apply_release(unit, pl)
			end)
			if ok then
				n = n + 1
			else
				skipped = skipped + 1
			end
		end
		self:_hint("Hostage Commander: release x" .. tostring(n) .. (skipped > 0 and (" (ignored " .. tostring(skipped) .. ")") or ""), true)
	end, opts)
end

function HC:_player_basis()
	local pl = self:_local_player()
	if not alive(pl) or not pl.movement then
		return nil
	end
	local mv = pl:movement()
	return pl, mv:m_pos(), mv:m_fwd(), mv:m_right()
end

function HC:_formation_positions(mode, center, fwd, right, count)
	local positions = {}
	local spacing = tonumber(self._settings.formation_spacing) or 140
	local radius = tonumber(self._settings.formation_radius) or 220
	if count <= 0 then
		return positions
	end
	if mode == "line" then
		local mid = (count - 1) * 0.5
		for i = 1, count do
			local offset = (i - 1 - mid) * spacing
			positions[i] = center + right * offset
		end
		return positions
	end
	if mode == "circle" then
		local step = math.pi * 2 / count
		for i = 1, count do
			local a = (i - 1) * step
			local x = math.cos(a) * radius
			local y = math.sin(a) * radius
			positions[i] = center + right * x + fwd * y
		end
		return positions
	end
	if mode == "perimeter" then
		local ring_size = 8
		local ring_step = spacing * 1.15
		for i = 1, count do
			local ring = math.floor((i - 1) / ring_size)
			local ring_first = ring * ring_size + 1
			local ring_count = math.min(ring_size, count - ring * ring_size)
			local idx = i - ring_first
			local step = math.pi * 2 / ring_count
			local a = idx * step + ring * 0.35
			local r = radius + ring * ring_step
			local x = math.cos(a) * r
			local y = math.sin(a) * r
			positions[i] = center + right * x + fwd * y
		end
		return positions
	end
	if mode == "column" then
		for i = 1, count do
			positions[i] = center + fwd * (-(i - 1) * spacing)
		end
		return positions
	end
	for i = 1, count do
		positions[i] = center
	end
	return positions
end

function HC:_deploy_formation(mode, center, fwd, right, opts)
	opts = opts or {}
	self:_with_hostages(function(hostages)
		local pl = self:_local_player()
		if not alive(pl) then
			return
		end
		local positions = self:_formation_positions(mode, center, fwd, right, #hostages)
		local n, skipped = 0, 0
		for i, u in ipairs(hostages) do
			local unit = u
			local pos = positions[i]
			local ok = self:_issue_with_extra_delay(unit, "deploy_" .. tostring(mode), (i - 1) * 0.05, function()
				self:_apply_move_to(unit, pos, pl, {
					complete_clbk = function(done_unit)
						self:_apply_stay(done_unit, pl)
					end
				})
			end)
			if ok then
				n = n + 1
			else
				skipped = skipped + 1
			end
		end
		self:_hint("Hostage Commander: " .. tostring(mode) .. " x" .. tostring(n) .. (skipped > 0 and (" (ignored " .. tostring(skipped) .. ")") or ""), true)
	end, opts)
end

function HC:CmdLineFormation(opts)
	local pl, center, fwd, right = self:_player_basis()
	if not pl then
		return
	end
	self:_deploy_formation("line", center, fwd, right, opts)
end

function HC:CmdCircleFormation(opts)
	local pl, center, fwd, right = self:_player_basis()
	if not pl then
		return
	end
	self:_deploy_formation("circle", center, fwd, right, opts)
end

function HC:CmdPerimeterFormation(opts)
	local pl, center, fwd, right = self:_player_basis()
	if not pl then
		return
	end
	self:_deploy_formation("perimeter", center, fwd, right, opts)
end

function HC:CmdDeployColumn(opts)
	local pl, center, fwd, right = self:_player_basis()
	if not pl then
		return
	end
	self:_deploy_formation("column", center, fwd, right, opts)
end

function HC:SetSafeSpot()
	local pl, center = self:_player_basis()
	if not pl then
		return
	end
	self._safe_spot = {
		pos = mvector3.copy(center),
		t = os.time()
	}
	self:_hint("Hostage Commander: safe spot set", true)
end

function HC:CmdMoveToSafeSpot(opts)
	if not self._safe_spot or not self._safe_spot.pos then
		self:_hint("Hostage Commander: no safe spot", true)
		return
	end
	local pl, _, fwd, right = self:_player_basis()
	if not pl then
		return
	end
	local center = self._safe_spot.pos
	opts = opts or {}
	local mode = opts.mode or "circle"
	self:_deploy_formation(mode, center, fwd, right, opts)
end

function HC:CmdScout(opts)
	if not self:_require_server() then
		return
	end
	local pl, ppos, pfwd = self:_player_basis()
	if not pl then
		return
	end
	local target = self:_interaction_target_unit()
	if not self:_is_tied_hostage_unit(target) then
		target = nil
	end
	local hostages = self:_civilian_hostages_sorted()
	if not target then
		for _, u in ipairs(hostages) do
			local e = self:_hostage_entry(u)
			local s = self._runtime.active_squad or 0
			if s == 0 or (e and e.squad == s) then
				target = u
				break
			end
		end
	end
	if not target then
		self:_hint("Hostage Commander: no hostage to scout", true)
		return
	end
	local dist = tonumber(self._settings.scout_distance) or 1200
	local goal = ppos + pfwd * dist
	local unit = target
	local ok = self:_issue(unit, "scout", function()
		self:_apply_move_to(unit, goal, pl, {
			complete_clbk = function(done_unit)
				self:_apply_stay(done_unit, pl)
				if alive(done_unit) and done_unit:movement() then
					local rad = tonumber(self._settings.lookout_mark_radius) or 1200
					local enemy_unit = self:_nearest_enemy_to(done_unit:movement():m_pos(), rad * rad)
					if alive(enemy_unit) and enemy_unit:contour() then
						local dur = tonumber(self._settings.lookout_mark_duration) or 3.5
						local base = self:_whisper_mode() and 13.5 or 4.5
						local mult = _clamp(dur / base, 0.2, 3)
						pcall(function()
							enemy_unit:contour():add("mark_enemy", true, mult)
						end)
						self:_hint("Hostage Commander: scout spotted enemy", false)
					end
				end
			end
		})
	end)
	if ok then
		self:_hint("Hostage Commander: scout", true)
	else
		self:_hint("Hostage Commander: scout ignored", true)
	end
end

function HC:CmdDistract(opts)
	if not self:_require_server() then
		return
	end
	local t = _time()
	local pl = self:_local_player()
	if not alive(pl) then
		return
	end
	local hot = self:_enemy_weapons_hot()
	local st = self:_groupai_state()
	local filter = st and st.get_unit_type_filter and st:get_unit_type_filter("civilians_enemies") or nil
	local function _ping(unit)
		if not hot then
			return
		end
		if not st or not filter or not st.propagate_alert then
			return
		end
		if not alive(unit) then
			return
		end
		local pos = unit:movement() and unit:movement():m_pos() or unit:position()
		pcall(function()
			st:propagate_alert({ "aggression", pos, 1200, filter, unit })
		end)
	end
	local cd = tonumber(self._settings.distract_cooldown) or 12
	local hit = 0
	local target = self:_interaction_target_unit()
	if self:_is_tied_hostage_unit(target) then
		local e = self:_hostage_entry(target)
		if (e.last_distract_t or 0) + cd <= t then
			e.last_distract_t = t
			if target:sound() and target:sound().say then
				pcall(function()
					target:sound():say("a02x_any", true)
				end)
			end
			_ping(target)
			hit = 1
		end
	else
		self:_with_hostages(function(hostages)
			for _, u in ipairs(hostages) do
				local e = self:_hostage_entry(u)
				if e and e.role == "distractor" and (e.last_distract_t or 0) + cd <= t then
					e.last_distract_t = t
					if u:sound() and u:sound().say then
						pcall(function()
							u:sound():say("a02x_any", true)
						end)
					end
					_ping(u)
					hit = hit + 1
				end
			end
		end, opts)
	end
	if hit > 0 then
		self:_hint("Hostage Commander: distract x" .. tostring(hit), true)
	else
		self:_hint("Hostage Commander: distract cooldown", true)
	end
end

function HC:ToggleAutoStayOnLoud()
	self._settings.auto_stay_on_loud = not self._settings.auto_stay_on_loud
	self:Save()
	self:_hint("Hostage Commander: auto stay on loud = " .. tostring(self._settings.auto_stay_on_loud), true)
end

function HC:ToggleAutoFollowInStealth()
	self._settings.auto_follow_in_stealth = not self._settings.auto_follow_in_stealth
	self:Save()
	self:_hint("Hostage Commander: auto follow in stealth = " .. tostring(self._settings.auto_follow_in_stealth), true)
end

function HC:ToggleAutoDeployWhenIdle()
	self._settings.auto_deploy_when_idle = not self._settings.auto_deploy_when_idle
	self._runtime.auto_deployed = nil
	self._runtime.idle_t = 0
	self:Save()
	self:_hint("Hostage Commander: auto deploy when idle = " .. tostring(self._settings.auto_deploy_when_idle), true)
end

function HC:ToggleAutoAssignRoles()
	self._settings.auto_assign_roles = not self._settings.auto_assign_roles
	self:Save()
	self:_hint("Hostage Commander: auto assign roles = " .. tostring(self._settings.auto_assign_roles), true)
end

function HC:ToggleNotify()
	self._settings.notify = not self._settings.notify
	self:Save()
	self:_hint("Hostage Commander: notify = " .. tostring(self._settings.notify), true)
end

function HC:AdjustFormationRadius(delta)
	local v = tonumber(self._settings.formation_radius) or 220
	v = _clamp(v + (tonumber(delta) or 0), 60, 800)
	self._settings.formation_radius = v
	self:Save()
	self:_hint("Hostage Commander: radius = " .. tostring(v), true)
end

function HC:AdjustFormationSpacing(delta)
	local v = tonumber(self._settings.formation_spacing) or 140
	v = _clamp(v + (tonumber(delta) or 0), 40, 400)
	self._settings.formation_spacing = v
	self:Save()
	self:_hint("Hostage Commander: spacing = " .. tostring(v), true)
end

function HC:AdjustIdleSeconds(delta)
	local v = tonumber(self._settings.idle_seconds) or 3.5
	v = _clamp(v + (tonumber(delta) or 0), 0.5, 12)
	self._settings.idle_seconds = v
	self._runtime.auto_deployed = nil
	self._runtime.idle_t = 0
	self:Save()
	self:_hint("Hostage Commander: idle = " .. tostring(v), true)
end

function HC:AddReputation(delta)
	if delta == nil then
		return
	end
	self._reputation = _clamp((tonumber(self._reputation) or 50) + (tonumber(delta) or 0), 0, 100)
	self:Save()
end

function HC:_squad_label(s)
	if s == 1 then
		return "Squad 1"
	end
	if s == 2 then
		return "Squad 2"
	end
	return "All"
end

function HC:CycleActiveSquad()
	local cur = tonumber(self._runtime.active_squad) or 0
	if cur == 0 then
		cur = 1
	elseif cur == 1 then
		cur = 2
	else
		cur = 0
	end
	self._runtime.active_squad = cur
	self:_hint("Hostage Commander: active = " .. self:_squad_label(cur), true)
end

function HC:_target_hostage()
	local u = self:_interaction_target_unit()
	if self:_is_tied_hostage_unit(u) then
		return u
	end
	return nil
end

function HC:_describe_target(unit)
	if not alive(unit) then
		return "Target: none"
	end
	local e = self:_hostage_entry(unit)
	return "Target: " .. tostring(unit:name() or unit:key()) .. "\nRole: " .. tostring(e.role) .. "\nSquad: " .. tostring(e.squad) .. "\nTrade: " .. tostring(e.trade_policy)
end

function HC:SetRoleForTarget(role)
	local u = self:_target_hostage()
	if not u then
		self:_hint("Hostage Commander: no target", true)
		return
	end
	local e = self:_hostage_entry(u)
	e.role = role or "none"
	e.last_role_t = _time()
	self:_hint("Hostage Commander: role = " .. tostring(e.role), true)
end

function HC:CycleRoleForTarget()
	local u = self:_target_hostage()
	if not u then
		self:_hint("Hostage Commander: no target", true)
		return
	end
	local e = self:_hostage_entry(u)
	e.role = self:_cycle_value(self._role_order, e.role)
	e.last_role_t = _time()
	self:_hint("Hostage Commander: role = " .. tostring(e.role), true)
end

function HC:CycleSquadForTarget()
	local u = self:_target_hostage()
	if not u then
		self:_hint("Hostage Commander: no target", true)
		return
	end
	local e = self:_hostage_entry(u)
	e.squad = (tonumber(e.squad) or 1) == 1 and 2 or 1
	self:_hint("Hostage Commander: squad = " .. tostring(e.squad), true)
end

function HC:CycleTradePolicyForTarget()
	local u = self:_target_trade_hostage()
	if not u then
		self:_hint("Hostage Commander: no target", true)
		return
	end
	local e = self:_hostage_entry(u)
	e.trade_policy = self:_cycle_value(self._trade_policy_order, e.trade_policy)
	self:_hint("Hostage Commander: trade = " .. tostring(e.trade_policy), true)
end

function HC:_auto_assign_role(entry)
	if not self._settings.auto_assign_roles or entry.auto_assigned then
		return
	end
	local rep = self:_rep()
	local r = math.random()
	local bonus = rep / 100
	local w_medic = 0.08 + 0.06 * bonus
	local w_lookout = 0.16 + 0.08 * bonus
	local w_hacker = 0.06 + 0.06 * bonus
	local w_shield = 0.08 + 0.07 * bonus
	local w_distract = 0.07 + 0.05 * bonus
	local sum = w_medic + w_lookout + w_hacker + w_shield + w_distract
	local w_none = math.max(0.15, 1 - sum)
	sum = sum + w_none
	r = r * sum
	if r < w_medic then
		entry.role = "medic"
	elseif r < w_medic + w_lookout then
		entry.role = "lookout"
	elseif r < w_medic + w_lookout + w_hacker then
		entry.role = "hacker"
	elseif r < w_medic + w_lookout + w_hacker + w_shield then
		entry.role = "shield"
	elseif r < w_medic + w_lookout + w_hacker + w_shield + w_distract then
		entry.role = "distractor"
	else
		entry.role = "none"
	end
	entry.auto_assigned = true
end

function HC:_scan_hostages()
	local seen = {}
	local st = self:_groupai_state()
	local keys = st and st.all_hostages and st:all_hostages() or nil
	local enemy = managers and managers.enemy
	local civs = enemy and enemy.all_civilians and enemy:all_civilians() or nil
	local cops = enemy and enemy.all_enemies and enemy:all_enemies() or nil
	if type(keys) == "table" then
		for _, h_key in ipairs(keys) do
			seen[h_key] = true
			local unit = nil
			local is_civ = false
			if civs and civs[h_key] and alive(civs[h_key].unit) then
				unit = civs[h_key].unit
				is_civ = true
			elseif cops and cops[h_key] and alive(cops[h_key].unit) then
				unit = cops[h_key].unit
			end
			if alive(unit) then
				local e = self:_hostage_entry(unit)
				if e then
					e.kind = is_civ and "civilian" or "cop"
					if is_civ then
						self:_auto_assign_role(e)
					end
				end
			end
		end
	else
		local hostages = self:_civilian_hostages_sorted()
		for _, u in ipairs(hostages) do
			seen[u:key()] = true
			local e = self:_hostage_entry(u)
			if e then
				e.kind = "civilian"
				self:_auto_assign_role(e)
			end
		end
	end
	self._runtime.hostage_keys = seen
	for k, _ in pairs(self._hostage_state) do
		if not seen[k] then
			self._hostage_state[k] = nil
		end
	end
end

function HC:_tick_marks(t)
	local cams = self._marks.cameras
	for k, m in pairs(cams) do
		if not m or not alive(m.unit) or m.t_end <= t then
			if m and alive(m.unit) and m.unit:contour() then
				pcall(function()
					m.unit:contour():remove("mark_unit_friendly", true)
				end)
			end
			cams[k] = nil
		end
	end
end

function HC:_update_medic(t, dt)
	local pl = self:_local_player()
	if not alive(pl) then
		return
	end
	local dmg = pl:character_damage()
	if not dmg or not dmg.get_real_health or not dmg._max_health then
		return
	end
	local max_h = dmg:_max_health()
	local cur_h = dmg:get_real_health()
	if cur_h >= max_h then
		return
	end
	local rad = tonumber(self._settings.medic_radius) or 650
	local rad_sq = rad * rad
	local heal_rate = tonumber(self._settings.medic_heal_per_second) or 0.35
	local rep = self:_rep()
	local mul = 0.75 + rep / 200
	local heal = heal_rate * mul * dt
	if heal <= 0 then
		return
	end
	local ppos = pl:movement():m_pos()
	for u_key, e in pairs(self._hostage_state) do
		if e.role == "medic" then
			local unit = nil
			local civ = managers.enemy and managers.enemy:all_civilians() and managers.enemy:all_civilians()[u_key]
			if civ then
				unit = civ.unit
			end
			if alive(unit) and unit:movement() and mvector3.distance_sq(ppos, unit:movement():m_pos()) <= rad_sq then
				pcall(function()
					dmg:restore_health(heal, true, true)
				end)
				return
			end
		end
	end
end

function HC:_nearest_enemy_to(pos, max_dist_sq)
	local enemy = managers and managers.enemy
	if not enemy or not enemy.all_enemies then
		return nil
	end
	local best_u, best_d = nil, nil
	for _, d in pairs(enemy:all_enemies()) do
		local u = d and d.unit
		if alive(u) and u:movement() then
			local dp = mvector3.distance_sq(pos, u:movement():m_pos())
			if dp <= max_dist_sq and (not best_d or dp < best_d) then
				best_d = dp
				best_u = u
			end
		end
	end
	return best_u
end

function HC:_update_lookout(t)
	local rad = tonumber(self._settings.lookout_mark_radius) or 1200
	local rad_sq = rad * rad
	local cd = tonumber(self._settings.lookout_ping_cooldown) or 6
	local dur = tonumber(self._settings.lookout_mark_duration) or 3.5
	local base = self:_whisper_mode() and 13.5 or 4.5
	local mult = _clamp(dur / base, 0.2, 3)
	for u_key, e in pairs(self._hostage_state) do
		if e.role == "lookout" and (e.last_ping_t or 0) + cd <= t then
			local civ = managers.enemy and managers.enemy:all_civilians() and managers.enemy:all_civilians()[u_key]
			local unit = civ and civ.unit or nil
			if alive(unit) and unit:movement() then
				local pos = unit:movement():m_pos()
				local enemy_unit = self:_nearest_enemy_to(pos, rad_sq)
				if alive(enemy_unit) and enemy_unit:contour() then
					e.last_ping_t = t
					pcall(function()
						enemy_unit:contour():add("mark_enemy", true, mult)
					end)
					self:_hint("Hostage Commander: lookout marked enemy", false)
				end
			end
		end
	end
end

function HC:_update_hacker(t)
	local st = self:_groupai_state()
	if not st or not st._security_cameras then
		return
	end
	local rad = tonumber(self._settings.hacker_mark_radius) or 2600
	local rad_sq = rad * rad
	local cd = tonumber(self._settings.hacker_mark_cooldown) or 18
	local dur = tonumber(self._settings.hacker_mark_duration) or 6
	local whisper = self:_whisper_mode()
	local tape_lvl = managers.player and managers.player.upgrade_level and managers.player:upgrade_level("player", "tape_loop_duration", 0) or 0
	local can_tape = whisper and tape_lvl > 0
	for u_key, e in pairs(self._hostage_state) do
		if e.role == "hacker" and (e.last_hack_t or 0) + cd <= t then
			local civ = managers.enemy and managers.enemy:all_civilians() and managers.enemy:all_civilians()[u_key]
			local unit = civ and civ.unit or nil
			if alive(unit) and unit:movement() then
				local pos = unit:movement():m_pos()
				local marked = 0
				local tape_started = false
				for c_key, cam in pairs(st._security_cameras) do
					if alive(cam) and cam:contour() and cam:movement() and mvector3.distance_sq(pos, cam:movement():m_pos()) <= rad_sq then
						if can_tape and not tape_started and cam:base() and cam:base().start_tape_loop then
							tape_started = pcall(function()
								cam:base():start_tape_loop()
							end) and true or false
						end
						local m = self._marks.cameras[c_key]
						if not m then
							pcall(function()
								cam:contour():add("mark_unit_friendly", true)
							end)
							self._marks.cameras[c_key] = { unit = cam, t_end = t + dur }
							marked = marked + 1
							if marked >= 6 then
								break
							end
						end
					end
				end
				if tape_started then
					e.last_hack_t = t
					self:_hint("Hostage Commander: hacker looped camera", false)
				elseif marked > 0 then
					e.last_hack_t = t
					self:_hint("Hostage Commander: hacker marked cameras x" .. tostring(marked), false)
				end
			end
		end
	end
end

function HC:_auto_manage(t, dt)
	if not self:_is_server() then
		return
	end
	local pl = self:_local_player()
	if not alive(pl) or not pl:movement() then
		return
	end
	local pos = pl:movement():m_pos()
	if not self._runtime.last_player_pos then
		self._runtime.last_player_pos = mvector3.copy(pos)
		self._runtime.idle_t = 0
		self._runtime.auto_deployed = nil
		return
	end
	local moved_sq = mvector3.distance_sq(self._runtime.last_player_pos, pos)
	if moved_sq > 16000 then
		mvector3.set(self._runtime.last_player_pos, pos)
		self._runtime.idle_t = 0
		self._runtime.auto_deployed = nil
	else
		self._runtime.idle_t = (self._runtime.idle_t or 0) + dt
	end
	local whisper = self:_whisper_mode()
	local hot = self:_enemy_weapons_hot()
	if hot and self._settings.auto_stay_on_loud and (self._runtime.last_auto_cmd_t or 0) + 1.2 <= t then
		self._runtime.last_auto_cmd_t = t
		self:CmdStayAll(true)
		return
	end
	if whisper then
		if self._settings.auto_follow_in_stealth and (self._runtime.last_auto_cmd_t or 0) + 1.8 <= t and (self._runtime.idle_t or 0) < (tonumber(self._settings.idle_seconds) or 3.5) then
			self._runtime.last_auto_cmd_t = t
			self:CmdColumnFormation()
			return
		end
		if self._settings.auto_deploy_when_idle and not self._runtime.auto_deployed and (self._runtime.idle_t or 0) >= (tonumber(self._settings.idle_seconds) or 3.5) then
			self._runtime.auto_deployed = true
			self:CmdCircleFormation()
			return
		end
	end
end

function HC:Update(t, dt)
	if not dt then
		return
	end
	if t and (self._runtime.last_hostage_scan_t or 0) + 1.0 <= t then
		self._runtime.last_hostage_scan_t = t
		self:_scan_hostages()
	end
	self:_tick_marks(t or _time())
	self:_update_medic(t or _time(), dt)
	self:_update_lookout(t or _time())
	self:_update_hacker(t or _time())
	self:_update_role_contours(t or _time())
	if not self._runtime.disable_target_feedback then
		local ok, err = pcall(function()
			self:_update_target_feedback(t or _time())
		end)
		if not ok then
			self._runtime.disable_target_feedback = true
			_log("Target feedback disabled due to error: " .. tostring(err))
			self:_clear_target_contour(self._runtime.target_unit)
			self:_set_target_hud(nil)
		end
	end
	self:_auto_manage(t or _time(), dt)
end

function HC:_snapshot()
	local hostages = self:_civilian_hostages_sorted()
	local snap = {
		total = #hostages,
		squad1 = 0,
		squad2 = 0,
		roles = {},
		trade = { normal = 0, protected = 0, priority = 0 }
	}
	for _, u in ipairs(hostages) do
		local e = self:_hostage_entry(u)
		local sq = tonumber(e and e.squad) or 1
		if sq == 1 then
			snap.squad1 = snap.squad1 + 1
		else
			snap.squad2 = snap.squad2 + 1
		end
		local r = e and e.role or "none"
		snap.roles[r] = (snap.roles[r] or 0) + 1
		local tp = e and e.trade_policy or "normal"
		if snap.trade[tp] ~= nil then
			snap.trade[tp] = snap.trade[tp] + 1
		end
	end
	return snap
end

function HC:MenuText()
	local snap = self:_snapshot()
	local rep = self:_rep()
	local active = tonumber(self._runtime.active_squad) or 0
	local safe = self._safe_spot and "SET" or "NONE"
	local lines = {
		"Hostages: " .. tostring(snap.total) .. " (S1 " .. tostring(snap.squad1) .. ", S2 " .. tostring(snap.squad2) .. ")",
		"Active: " .. self:_squad_label(active),
		"Reputation: " .. tostring(rep),
		"Safe spot: " .. safe,
		"Roles: medic " .. tostring(snap.roles.medic or 0) .. ", lookout " .. tostring(snap.roles.lookout or 0) .. ", hacker " .. tostring(snap.roles.hacker or 0) .. ", shield " .. tostring(snap.roles.shield or 0) .. ", distractor " .. tostring(snap.roles.distractor or 0),
		"Trade: protected " .. tostring(snap.trade.protected or 0) .. ", priority " .. tostring(snap.trade.priority or 0),
		"Auto loud stay: " .. tostring(self._settings.auto_stay_on_loud),
		"Auto stealth follow: " .. tostring(self._settings.auto_follow_in_stealth),
		"Auto deploy idle: " .. tostring(self._settings.auto_deploy_when_idle) .. " (" .. tostring(self._settings.idle_seconds) .. "s)",
		"Auto roles: " .. tostring(self._settings.auto_assign_roles),
		"Role contours: " .. tostring(self._settings.role_contours),
		"Target contours: " .. tostring(self._settings.target_contours),
		"Target HUD: " .. tostring(self._settings.target_hud),
		"Debug: " .. tostring(self._settings.debug)
	}
	return table.concat(lines, "\n")
end

function HC:OpenMainMenu()
	if not QuickMenu then
		self:_hint("Hostage Commander: QuickMenu missing", true)
		return
	end
	local options = {
		{ text = "Commands", callback = function() self:OpenCommandsMenu() end },
		{ text = "Formations", callback = function() self:OpenFormationMenu() end },
		{ text = "Target / Roles", callback = function() self:OpenTargetMenu() end },
		{ text = "Trade", callback = function() self:OpenTradeMenu() end },
		{ text = "Settings", callback = function() self:OpenSettingsMenu() end },
		{ text = "Cycle Active Squad", callback = function() self:CycleActiveSquad() end },
		{ text = "Close", is_cancel_button = true }
	}
	return QuickMenu:new("Hostage Commander", self:MenuText(), options, true)
end

function HC:OpenCommandsMenu()
	if not QuickMenu then
		return
	end
	local options = {
		{ text = "Follow", callback = function() self:CmdFollowAll() end },
		{ text = "Stay", callback = function() self:CmdStayAll(false) end },
		{ text = "Column (follow)", callback = function() self:CmdColumnFormation() end },
		{ text = "Deploy Line", callback = function() self:CmdLineFormation() end },
		{ text = "Deploy Circle", callback = function() self:CmdCircleFormation() end },
		{ text = "Deploy Perimeter", callback = function() self:CmdPerimeterFormation() end },
		{ text = "Deploy Column (static)", callback = function() self:CmdDeployColumn() end },
		{ text = "Scout", callback = function() self:CmdScout() end },
		{ text = "Distract", callback = function() self:CmdDistract() end },
		{ text = "Release", callback = function() self:CmdReleaseAll() end },
		{ text = "Back", is_cancel_button = true, callback = function() self:OpenMainMenu() end }
	}
	return QuickMenu:new("Hostage Commander: Commands", self:MenuText(), options, true)
end

function HC:OpenFormationMenu()
	if not QuickMenu then
		return
	end
	local options = {
		{ text = "Set Safe Spot", callback = function() self:SetSafeSpot() end },
		{ text = "Move to Safe Spot", callback = function() self:CmdMoveToSafeSpot() end },
		{ text = "Perimeter to Safe Spot", callback = function() self:CmdMoveToSafeSpot({ mode = "perimeter" }) end },
		{ text = "Radius +20", callback = function() self:AdjustFormationRadius(20) end },
		{ text = "Radius -20", callback = function() self:AdjustFormationRadius(-20) end },
		{ text = "Spacing +10", callback = function() self:AdjustFormationSpacing(10) end },
		{ text = "Spacing -10", callback = function() self:AdjustFormationSpacing(-10) end },
		{ text = "Back", is_cancel_button = true, callback = function() self:OpenMainMenu() end }
	}
	return QuickMenu:new("Hostage Commander: Formations", self:MenuText(), options, true)
end

function HC:OpenTargetMenu()
	if not QuickMenu then
		return
	end
	local u = self:_target_hostage()
	local text = self:MenuText() .. "\n\n" .. self:_describe_target(u)
	local options = {
		{ text = "Cycle Role", callback = function() self:CycleRoleForTarget() end },
		{ text = "Cycle Squad", callback = function() self:CycleSquadForTarget() end },
		{ text = "Cycle Trade Policy", callback = function() self:CycleTradePolicyForTarget() end },
		{ text = "Role: Medic", callback = function() self:SetRoleForTarget("medic") end },
		{ text = "Role: Lookout", callback = function() self:SetRoleForTarget("lookout") end },
		{ text = "Role: Hacker", callback = function() self:SetRoleForTarget("hacker") end },
		{ text = "Role: Shield", callback = function() self:SetRoleForTarget("shield") end },
		{ text = "Role: Distractor", callback = function() self:SetRoleForTarget("distractor") end },
		{ text = "Role: None", callback = function() self:SetRoleForTarget("none") end },
		{ text = "Back", is_cancel_button = true, callback = function() self:OpenMainMenu() end }
	}
	return QuickMenu:new("Hostage Commander: Target", text, options, true)
end

function HC:ClearTradePolicies()
	for _, e in pairs(self._hostage_state) do
		e.trade_policy = "normal"
	end
	self:_hint("Hostage Commander: trade policies cleared", true)
end

function HC:OpenTradeMenu()
	if not QuickMenu then
		return
	end
	local snap = self:_snapshot()
	local text = self:MenuText() .. "\n\nProtected: " .. tostring(snap.trade.protected or 0) .. "\nPriority: " .. tostring(snap.trade.priority or 0)
	local options = {
		{ text = "Cycle Target Trade Policy", callback = function() self:CycleTradePolicyForTarget() end },
		{ text = "Clear All Trade Policies", callback = function() self:ClearTradePolicies() end },
		{ text = "Back", is_cancel_button = true, callback = function() self:OpenMainMenu() end }
	}
	return QuickMenu:new("Hostage Commander: Trade", text, options, true)
end

function HC:OpenSettingsMenu()
	if not QuickMenu then
		return
	end
	local options = {
		{ text = "Toggle notify", callback = function() self:ToggleNotify() end },
		{ text = "Toggle debug", callback = function() self:ToggleDebug() end },
		{ text = "Dump diagnostics (to saves)", callback = function() self:DumpDiagnostics() end },
		{ text = "Toggle auto stay on loud", callback = function() self:ToggleAutoStayOnLoud() end },
		{ text = "Toggle auto follow in stealth", callback = function() self:ToggleAutoFollowInStealth() end },
		{ text = "Toggle auto deploy when idle", callback = function() self:ToggleAutoDeployWhenIdle() end },
		{ text = "Idle +0.5s", callback = function() self:AdjustIdleSeconds(0.5) end },
		{ text = "Idle -0.5s", callback = function() self:AdjustIdleSeconds(-0.5) end },
		{ text = "Toggle auto assign roles", callback = function() self:ToggleAutoAssignRoles() end },
		{ text = "Toggle role contours", callback = function() self:ToggleRoleContours() end },
		{ text = "Toggle target contours", callback = function() self:ToggleTargetContours() end },
		{ text = "Toggle target HUD", callback = function() self:ToggleTargetHUD() end },
		{ text = "Back", is_cancel_button = true, callback = function() self:OpenMainMenu() end }
	}
	return QuickMenu:new("Hostage Commander: Settings", self:MenuText(), options, true)
end

function HC:OpenMenu()
	local t = _time()
	if t < (self._runtime.last_menu_t + 0.2) then
		return
	end
	self._runtime.last_menu_t = t
	return self:OpenMainMenu()
end

HC:Load()
HC:_ensure_default_keybind()

Hooks:Add("GameSetupUpdate", "HostageCommander_Update", function(t, dt)
	HC:Update(t, dt)
end)

_log("Loaded v" .. tostring(HC._version) .. " (WIP TEST BUILD)")