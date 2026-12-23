local qLocalization = (function()
	local lib = {}

	local a = function(...)
		return ...
	end

	local state = {
		lang = Menu.Find("SettingsHidden", "", "", "", "Main", "Language"),
		instances = {},
	}

	local setters = {
		ToolTip = "tooltip",
	}

	local helpers
	do
		helpers = {
			resolve = a(function(root, path)
				if type(path) ~= "string" or path == "" or path:sub(1, 1) == "." or path:sub(-1) == "." or path:find("..", 1, true) then
					return nil
				end

				for key in path:gmatch("[^.]+") do
					if type(root) ~= "table" then
						return nil
					end

					root = root[key]
				end

				if type(root) == "string" then return root end
				return nil
			end),

			is_object = a(function(value)
				return type(value) == "table" or type(value) == "userdata"
			end),

			has_method = a(function(object, name)
				return helpers.is_object(object) and type(object[name]) == "function"
			end),

			is_menu_object = a(function(value)
				return helpers.has_method(value, "Name") and helpers.has_method(value, "Type")
			end),

			is_list = a(function(value)
				if type(value) ~= "table" or #value == 0 then
					return false
				end

				for i = 1, #value do
					if type(value[i]) ~= "string" then
						return false
					end
				end

				return true
			end),

			is_indexed_list = a(function(object)
				return helpers.has_method(object, "List") and not helpers.has_method(object, "ListEnabled")
			end),
		}
	end

	function lib.new(translations)
		local languages = {}

		for i, name in ipairs(state.lang and state.lang:List() or {}) do
			local code = name:match("%a+")
			if code then languages[i - 1] = code end
		end

		local localization = {
			translations = translations,
			languages = languages,
			objects = {},
			targets = setmetatable({}, { __mode = "k" }),
		}

		local methods
		do
			methods = {
				get_language = a(function(language_index)
					if language_index == nil and state.lang then
						language_index = state.lang:Get()
					end

					local code = localization.languages[language_index]
					if not code then return "en" end
					if localization.translations[code] then return code end
					code = code:lower()
					if localization.translations[code] then return code end
					code = code:sub(1, 2)
					return localization.translations[code] and code or "en"
				end),

				localize = a(function(path, language_index)
					if type(path) ~= "string" then
						return path
					end

					local language = methods.get_language(language_index)

					return helpers.resolve(localization.translations[language], path)
						or helpers.resolve(localization.translations.en, path)
						or path
				end),

				has = a(function(path)
					if type(path) ~= "string" or path == "" then return false end
					for _, dictionary in pairs(localization.translations) do
						if helpers.resolve(dictionary, path) ~= nil then return true end
					end
					return false
				end),

				localize_items = a(function(items, language_index)
					local result, localized = {}, false

					for i = 1, #items do
						local value = items[i]

						if methods.has(value) then
							result[i] = methods.localize(value, language_index)
							localized = true
						else
							result[i] = value
						end
					end

					return result, localized
				end),

				apply = a(function(object, kind, path, language_index)
					if kind == "label" then
						if methods.has(path) then
							object:ForceLocalization(methods.localize(path, language_index))
						end
					elseif kind == "tooltip" then
						object:ToolTip(methods.localize(path, language_index))
					elseif kind == "items" then
						local value = object:Get()

						object:Update((methods.localize_items(path, language_index)))
						object:Set(value)
					end
				end),

				track = a(function(object, kind, path, apply_now)
					local record = localization.objects[object]

					if path == nil then
						if record then
							record[kind] = nil
							if next(record) == nil then localization.objects[object] = nil end
						end
						return
					end

					if record == nil then
						record = {}
						localization.objects[object] = record
					end

					record[kind] = path

					if apply_now then
						methods.apply(object, kind, path)
					end
				end),

				register = a(function(object, path)
					object = localization.targets[object] or object
					if type(path) ~= "string" or path == "" or not helpers.has_method(object, "ForceLocalization") then
						return
					end

					methods.track(object, "label", path, true)
				end),

				update = a(function(language_index)
					for object, record in pairs(localization.objects) do
						for kind, path in pairs(record) do
							methods.apply(object, kind, path, language_index)
						end
					end
				end),

				wrap = a(function(target, bind_self)
					if not helpers.is_object(target) then
						return target
					end
					target = localization.targets[target] or target

					local proxy

					proxy = setmetatable({}, {
						__index = function(_, key)
							local member = target[key]

							if type(member) ~= "function" then
								return member
							end

							return function(...)
								local args = table.pack(...)

								if bind_self and args[1] == proxy then
									table.move(args, 2, args.n, 1)
									args[args.n] = nil
									args.n = args.n - 1
								end

								if key == "Switch" and args.n < 2 then
									args[2] = false
									args.n = 2
								end

								local name_path, item_paths, setter_path
								local update_items = key == "Update" and helpers.is_indexed_list(target)

								if setters[key] then
									if methods.has(args[1]) then
										setter_path = args[1]
										args[1] = methods.localize(args[1])
									end
								else
									local name_index = bind_self and 1 or args.n

									if methods.has(args[name_index]) then
										name_path = args[name_index]
									end

									local items_index

									if key == "Combo" then
										items_index = 2
									elseif update_items then
										items_index = 1
									end

									if items_index ~= nil and helpers.is_list(args[items_index]) then
										local items, localized = methods.localize_items(args[items_index])

										if localized then
											item_paths = table.move(args[items_index], 1, #items, 1, {})
											args[items_index] = items
										end
									end
								end

								local results

								if bind_self then
									results = table.pack(member(target, table.unpack(args, 1, args.n)))
								else
									results = table.pack(member(table.unpack(args, 1, args.n)))
								end

								if setters[key] and args.n > 0 then
									methods.track(target, setters[key], setter_path, false)
								elseif update_items and args.n > 0 then
									methods.track(target, "items", item_paths, false)
									item_paths = nil
								end

								for i = 1, results.n do
									local result = results[i]

									if helpers.is_menu_object(result) then
										if name_path then
											methods.register(result, name_path)
										end

										if item_paths then
											methods.track(result, "items", item_paths, false)
											item_paths = nil
										end

										results[i] = methods.wrap(result, true)
									end
								end

								if item_paths then
									methods.track(target, "items", item_paths, false)
								end

								return table.unpack(results, 1, results.n)
							end
						end,

						__newindex = function(_, key, value)
							target[key] = value
						end,
					})

					localization.targets[proxy] = target
					return proxy
				end),
			}
		end

		state.instances[methods] = true

		return {
			GetLanguage = methods.get_language,

			Get = methods.localize,
			Localize = methods.localize,

			Update = methods.update,
			Register = methods.register,

			Wrap = methods.wrap,

			WrapLibrary = function(library)
				return methods.wrap(library, false)
			end,
		}
	end

	if state.lang then
		state.lang:SetCallback(function(this)
			local language_index = this:Get()

			for methods in pairs(state.instances) do
				methods.update(language_index)
			end
		end, true)
	end

	return lib
end)()

local localization = qLocalization.new({
	en = {
		up_title = "Updates",
		up_auto = "Auto-update from GitHub",
		up_now = "Check and install",
		up_manual = "Update manually",
		up_error = "File check failed",
		up_restore = "Restore .bak",
		up_done = "Reload Lua",
		up_off = "Disabled",
		up_network = "GitHub unavailable",
		up_checking = "Checking...",
		up_current = "Up to date",
		up_wait = "Install after match",
		ca_native = "Chen combo",
		ca_heal = "Hand of God and HUD",
		ca_use = "Item usage",
		ca_cond = "Conditions",
		ca_open = "Open original Chen",
		ca_sync = "Refresh from Chen",
		ca_note = "Set the shared key to enable Chen and the army. Hold near a target to fight.",
		ch_13 = "Enable built-in Chen",
		ch_12 = "Chen + army (hold)",
		ch_11 = "Abilities",
		ch_26 = "Kill steal abilities",
		ch_9 = "Auto Save",
		ch_10 = "HP% Threshold",
		ch_7 = "Draw Indicator",
		ch_8 = "Draw Panel",
		ch_19 = "Important Items",
		ch_22 = "Semi-Important Items",
		ch_23 = "Utility Items",
		ch_20 = "Neutral Items",
		ch_21 = "Other Items",
		ch_24 = "Linkbreaker Items",
		ch_18 = "Distance from Target",
		ch_14 = "Only Attack when Active",
		ch_17 = "Use in Stun",
		ch_15 = "Use if HP Bigger than",
		ch_16 = "Use if HP Lower than",
		ch_25 = "Use if Teammates",
		ch_16_1 = "Use if HP Lower than 2",
		ch_25_1 = "Use if Teammates 2",
		ch_25_2 = "Use if Teammates 3",
		ch_25_3 = "Use if Teammates 4",
		ch_25_4 = "Use if Teammates 5",
		ch_26_1 = "Kill steal abilities 2",
		ca_restore = "Show map on the right", ca_map = "CAMPS", ca_units = "SQUAD", ca_close = "Collapse  -", ca_empty = "No creeps under control", ca_legend = "# Camp    S Stack    HP Healing", ca_all = "All", ca_none = "Clear", ca_light = "Radiant", ca_dark = "Dire", ca_main = "Army", ca_on = "Enable", ca_combo = "Army only (hold)",
		ca_farm = "Auto", ca_jungle = "Farm", ca_jobs = "Map and squads", ca_stack = "Auto stack", ca_sec = "Aggro second", ca_yes = "ON", ca_no = "OFF", ca_pause = "PAUSE", ca_tags = "Creep labels",
		ca_best = "Only S tier", ca_lang = "en", ca_anc = "Farm ancients",
	},
	ru = {
		up_title = "Обновления",
		up_auto = "Автообновление с GitHub",
		up_now = "Проверить и установить",
		up_manual = "Обнови вручную",
		up_error = "Ошибка проверки файла",
		up_restore = "Восстанови файл .bak",
		up_done = "Перезагрузи Lua",
		up_off = "Отключено",
		up_network = "GitHub недоступен",
		up_checking = "Проверка...",
		up_current = "Актуальная версия",
		up_wait = "Установка вне матча",
		ca_native = "Комбо Chen",
		ca_heal = "Hand of God и интерфейс",
		ca_use = "Использование",
		ca_cond = "Условия",
		ca_open = "Открыть исходного Chen",
		ca_sync = "Обновить из Chen",
		ca_note = "Назначение общей клавиши включает Chen. Удерживайте её над целью для атаки всей армией.",
		ch_13 = "Включить встроенного Chen",
		ch_12 = "Чен + армия (удерживать)",
		ch_11 = "Способности Chen",
		ch_26 = "Добивание способностями",
		ch_9 = "Автоспасение",
		ch_10 = "Порог здоровья, %",
		ch_7 = "Индикатор",
		ch_8 = "Панель Chen",
		ch_19 = "Основные предметы",
		ch_22 = "Дополнительные предметы",
		ch_23 = "Поддержка",
		ch_20 = "Нейтральные предметы",
		ch_21 = "Другие предметы",
		ch_24 = "Снятие блока заклинаний",
		ch_18 = "Дистанция до цели",
		ch_14 = "Атаковать только при эффекте",
		ch_17 = "Применять в оглушении",
		ch_15 = "Здоровье выше, %",
		ch_16 = "Здоровье ниже, %",
		ch_25 = "Союзников рядом",
		ch_16_1 = "Здоровье ниже, % 2",
		ch_25_1 = "Союзников рядом 2",
		ch_25_2 = "Союзников рядом 3",
		ch_25_3 = "Союзников рядом 4",
		ch_25_4 = "Союзников рядом 5",
		ch_26_1 = "Добивание способностями 2",
		ca_restore = "Показать карту справа", ca_map = "ЛАГЕРЯ", ca_units = "ОТРЯД", ca_close = "Свернуть  -", ca_empty = "Нет подконтрольных крипов", ca_legend = "# Лагерь    S Стак    HP Лечение", ca_all = "Все", ca_none = "Сброс", ca_light = "Свет", ca_dark = "Тьма", ca_main = "Армия", ca_on = "Включить", ca_combo = "Только армия (удерживать)",
		ca_farm = "Авто", ca_jungle = "Лес", ca_jobs = "Карта и отряды", ca_stack = "Автостак", ca_sec = "Секунда агра", ca_yes = "ВКЛ", ca_no = "ВЫКЛ", ca_pause = "ПАУЗА", ca_tags = "Метки крипов",
		ca_best = "Только ранг S", ca_lang = "ru", ca_anc = "Фармить древних",
	},
})
local UI = localization.WrapLibrary(Menu)
local L = localization.Get
local tab = UI.Create("Heroes","Hero List","Чен Хаус")
local hero_id = Engine.GetHeroIDByName("npc_dota_hero_chen")
if hero_id then tab:LinkHero(hero_id,Enum.Attributes.DOTA_ATTRIBUTE_INTELLECT) end
tab:Image("panorama/images/heroes/icons/npc_dota_hero_chen_png.vtex_c")
local army_page = tab:Create("Армия")
army_page:Icon("\u{f0c0}")
local group = army_page:Create("ca_main", Enum.GroupSide.Left)
local enabled = group:Switch("ca_on", true)
local combo = group:Bind("ca_combo", Enum.ButtonCode.KEY_NONE)
local farm,stop,drag,pressed = false,false,nil,false
local px,py,count = 24,nil,0
local stacking = group:Switch("ca_stack",true)
local stack_time = group:Slider("ca_sec",51,55,53)
local fountain
local ancient = group:Switch("ca_anc", false)
local tags = group:Switch("ca_tags", true)
local best = group:Switch("ca_best", false)
local native_enabled,native_key
local controllers,overrides = {},{}
local native_radius,spell_filter,enable_copy
local function army_control(active)
	if not active then
		for _,control in ipairs(overrides) do control:Set("Creeps",true) end
		if #overrides>0 then overrides={} end
		return
	end
	for _,control in ipairs(controllers) do
		if control:Get("Creeps") then
			control:Set("Creeps",false)
			overrides[#overrides+1]=control
		end
	end
end
local function native_active()
	return native_enabled and native_key and native_enabled:Get() and native_key:IsDown() and not Input.IsInputCaptured()
end
do
	local combat = tab:Create("Комбо")
	local loadout = tab:Create("Предметы")
	combat:Icon("\u{f05b}")
	loadout:Icon("\u{f466}")
	local battle = combat:Create("ca_native",Enum.GroupSide.Left)
	local heal = combat:Create("ca_heal",Enum.GroupSide.Right)
	local items = loadout:Create("ca_use",Enum.GroupSide.Left)
	local cond = loadout:Create("ca_cond",Enum.GroupSide.Right)
	native_radius = Menu.Find("Heroes","Hero List","Chen","Extra Settings","Target Selection","Search Range")
	for _,name in ipairs({"Units in Combo","Units in Combo##1"}) do
		local original = Menu.Find("Heroes","Hero List","Chen","Extra Settings","Units Controller",name)
		if original and original.List then
			for _,id in ipairs(original:List()) do
				if id=="Creeps" then controllers[#controllers+1]=original break end
			end
		end
	end
	local abilities = Menu.Find("Heroes","Hero List","Chen","Extra Settings","Units Controller","Abilities")
	if abilities and abilities.List then
		spell_filter={}
		for _,id in ipairs(abilities:List()) do spell_filter[id]=abilities end
	end
	local readers = {}
	local syncing = false
	local function refresh()
		syncing = true
		for _,read in ipairs(readers) do read() end
		syncing = false
	end
	local function link(parent,key,kind,path,lo,hi)
		local parts = {"Heroes","Hero List","Chen"}
		for part in path:gmatch("[^/]+") do parts[#parts+1]=part end
		local original = Menu.Find(table.unpack(parts))
		if not original then return end
		local copy
		if kind=="list" then
			if not original.ListEnabled or not original.List then return end
			local ids = original:List()
			if #ids==0 then return end
			if ids[1]:match("^item_") or ids[1]:match("^chen_") then
				local icons = {}
				for _,id in ipairs(ids) do
					local path_icon = id:match("^item_") and "items/"..id:sub(6) or "spellicons/"..id
					icons[#icons+1] = {id,"panorama/images/"..path_icon.."_png.vtex_c",original:Get(id)}
				end
				copy = parent:MultiSelect(key,icons,false)
			else
				copy = parent:MultiCombo(key,ids,original:ListEnabled())
			end
		elseif kind=="bind" then
			native_key = original
			copy = parent:Bind(key,original:Get())
		elseif kind=="switch" then
			if key=="ch_13" then native_enabled=original end
			copy = parent:Switch(key,original:Get())
			if key=="ch_13" then enable_copy=copy end
		else

			local value = original:Get()
			copy = parent:Slider(key,math.min(lo,value),math.max(hi,value),value)
		end
		local function transfer(source,dest)
			if kind=="list" then
				dest:Set(source:ListEnabled())
			elseif kind=="bind" then
				dest:Set(source:Get(0),source:Get(1))
			else
				dest:Set(source:Get())
			end
		end
		readers[#readers+1] = function() transfer(original,copy) end
		copy:SetCallback(function()
			if syncing then return end
			transfer(copy,original)
			if key=="ch_12" and native_enabled and copy:Get(0)~=Enum.ButtonCode.KEY_NONE then
				native_enabled:Set(true)
				syncing=true
				enable_copy:Set(true)
				syncing=false
			end
		end,false)
		if key=="ch_13" then copy:ToolTip(L("ca_note")) end
	end
	link(battle,"ch_13","switch","Main Settings/Hero Settings/Enable")
	link(battle,"ch_12","bind","Main Settings/Hero Settings/Combo Key")
	link(battle,"ch_11","list","Main Settings/Hero Settings/Abilities")
	link(battle,"ch_26","list","Main Settings/Kill Stealer/Abilities")
	link(battle,"ch_26_1","list","Main Settings/Kill Stealer/Abilities##1")
	link(heal,"ch_9","switch","Main Settings/Hand of God/Auto Save")
	link(heal,"ch_10","slider","Main Settings/Hand of God/HP% Threshold",0,100)
	link(heal,"ch_7","switch","Main Settings/Drawings Settings/Draw Indicator")
	link(heal,"ch_8","switch","Main Settings/Drawings Settings/Draw Panel")
	link(items,"ch_19","list","Main Settings/Items Settings/Items Usage/Items Usage/Important Items")
	link(items,"ch_22","list","Main Settings/Items Settings/Items Usage/Items Usage/Semi-Important Items")
	link(items,"ch_23","list","Main Settings/Items Settings/Items Usage/Items Usage/Utility Items")
	link(items,"ch_20","list","Main Settings/Items Settings/Items Usage/Items Usage/Neutral Items")
	link(items,"ch_21","list","Main Settings/Items Settings/Items Usage/Items Usage/Other Items")
	link(items,"ch_24","list","Main Settings/Items Settings/Linkbreaker Items")
	link(cond,"ch_18","slider","Main Settings/Items Settings/Items Usage/Items Usage/Distance from Target",-600,600)
	link(cond,"ch_14","list","Main Settings/Items Settings/Items Conditions/Items Conditions/Only Attack when Active")
	link(cond,"ch_17","list","Main Settings/Items Settings/Items Conditions/Items Conditions/Use in Stun")
	link(cond,"ch_15","slider","Main Settings/Items Settings/Items Conditions/Items Conditions/Use if HP Bigger than",0,100)
	link(cond,"ch_16","slider","Main Settings/Items Settings/Items Conditions/Items Conditions/Use if HP Lower than",0,100)
	link(cond,"ch_16_1","slider","Main Settings/Items Settings/Items Conditions/Items Conditions/Use if HP Lower than##1",0,100)
	link(cond,"ch_25","slider","Main Settings/Items Settings/Support Settings/Support Settings/Use if Teammates",0,5)
	link(cond,"ch_25_1","slider","Main Settings/Items Settings/Support Settings/Support Settings/Use if Teammates##1",0,5)
	link(cond,"ch_25_2","slider","Main Settings/Items Settings/Support Settings/Support Settings/Use if Teammates##2",0,5)
	link(cond,"ch_25_3","slider","Main Settings/Items Settings/Support Settings/Support Settings/Use if Teammates##3",0,5)
	link(cond,"ch_25_4","slider","Main Settings/Items Settings/Support Settings/Support Settings/Use if Teammates##4",0,5)
	battle:Button("ca_sync",refresh)
	battle:Button("ca_open",function()
		local original = Menu.Find("Heroes","Hero List","Chen")
		if original then original:Open() end
	end)
	refresh()
end

local profiles = {
	kobold = {"BB", "Gold", "Золото"},
	kobold_tunneler = {"AB", "Disarm", "Разоруж."},
	kobold_taskmaster = {"AA", "Speed", "Скорость"},
	centaur_outrunner = {"BB", "Resist", "Маг.защ."},
	centaur_khan = {"SA", "Stun", "Стан"},
	fel_beast = {"AB", "Haunt", "Проклятье"},
	polar_furbolg_champion = {"AA", "Haste", "Аура AS"},
	polar_furbolg_ursa_warrior = {"AS", "Clap", "Топот"},
	warpine_raider = {"AS", "Seeds", "Семена"},
	mud_golem = {"SA", "Boulder", "Камень"},
	mud_golem_split = {"AB", "Boulder", "Камень"},
	mud_golem_split_doom = {"AB", "Boulder", "Камень"},
	radigull = {"BB", "Egg", "Яйцо"},
	ogre_mauler = {"AS", "Smash", "Удар"},
	ogre_magi = {"AA", "Armor", "Броня"},
	giant_wolf = {"AB", "Fear", "Рык"},
	alpha_wolf = {"SS", "Damage", "Аура урона"},
	wildkin = {"AB", "Tornado", "Торнадо"},
	enraged_wildkin = {"AA", "Push", "Сдвиг"},
	satyr_soulstealer = {"AB", "Mana burn", "Жжёт ману"},
	satyr_hellcaller = {"AS", "Wave", "Волна"},
	prowler_acolyte = {"BA", "Aura", "Аура"},
	prowler_shaman = {"SA", "Root", "Корни"},
	eimermole = {"BA", "Aura", "Аура"},
	eimermole_foreman = {"AA", "Slam", "Удар"},
	odobenus_footman = {"BA", "Blight", "Порча"},
	odobenus_frostmage = {"AS", "Seeds", "Семена"},
	rock_golem = {"AA", "Weaken", "Ослабл."},
	granite_golem = {"SS", "HP aura", "Аура HP"},
	ice_shaman = {"AA", "Bomb", "Бомба"},
	frostbitten_golem = {"AB", "Cooldown", "Откат"},
	big_thunder_lizard = {"SS", "Slam+AS", "Удар+AS"},
	ogre_seal = {"AA", "Flop", "Прыжок"},
	ogre_seal_pup = {"BB", "Aura", "Аура"},
	small_thunder_lizard = {"AA", "Drums", "Барабаны"},
	gnoll_assassin = {"BA", "Poison", "Яд"},
	ghost = {"AB", "Slow", "Замедл."},
	dark_troll = {"SB", "Net", "Сетка"},
	dark_troll_warlord = {"AS", "Skeletons", "Скелеты"},
	satyr_trickster = {"SB", "Purge", "Развеять"},
	forest_troll_berserker = {"BC", "Pierce", "Пробой"},
	forest_troll_high_priest = {"AA", "Heal", "Лечение"},
	harpy_scout = {"BC", "Vision", "Обзор"},
	harpy_storm = {"AS", "Chain Lt.", "Молния"},
	black_drake = {"AB", "Spell amp", "Маг.урон"},
	black_dragon = {"SS", "Fireball", "Огонь"},
	tadpole = {"BC", "River", "Река"},
	froglet = {"AB", "Strike", "Удар"},
	grown_frog = {"AA", "Tendrils", "Щупальца"},
	ancient_frog = {"AA", "Swarm", "Стая"},
	froglet_mage = {"AB", "Bubble", "Пузырь"},
	grown_frog_mage = {"AB", "Bubble", "Пузырь"},
	ancient_frog_mage = {"AA", "Bubble", "Пузырь"},
}
local spells = {
	centaur_khan_war_stomp = {"area", 225, true, true},
	dark_troll_warlord_ensnare = {"unit", 550, true},
	mud_golem_hurl_big_boulder = {"point", 800, true, true},
	mud_golem_hurl_boulder = {"unit", 800, true},
	spawnlord_master_freeze = {"unit", 150, true},
	spawnlord_master_stomp = {"area", 225, false, true},
	polar_furbolg_ursa_warrior_thunder_clap = {"area", 260, false, true},
	big_thunder_lizard_slam = {"area", 230, false, true},
	big_thunder_lizard_frenzy = {"haste", 900, false, true},
	forest_troll_high_priest_heal = {"heal", 350, false, true},
	ogre_magi_frost_armor = {"armor", 800, false, true},
	giant_wolf_intimidate = {"area", 275},
	black_dragon_fireball = {"point", 1000, false, true},
	harpy_storm_chain_lightning = {"unit", 900, false, true},
	satyr_hellcaller_shockwave = {"point", 700, false, true},
	satyr_soulstealer_mana_burn = {"unit", 600},
	satyr_trickster_purge = {"unit", 400},
	warpine_raider_seed_shot = {"unit", 575, false, true},
	kobold_disarm = {"point", 500},
	fel_beast_haunt = {"unit", 600},
	ice_shaman_incendiary_bomb = {"unit", 700, false, true},
	ogre_bruiser_ogre_smash = {"point", 200, true, true},
	eimermole_miners_slam = {"point", 200, true, true},
	enraged_wildkin_tornado = {"point", 500},
	radigull_eggstremism = {"point", 400},
	frogmen_arm_of_the_deep = {"point", 275, false, true},
	frogmen_tendrils_of_the_deep = {"point", 300, false, true},
	frogmen_congregation_of_the_deep = {"area", 250, false, true},
	frogmen_water_bubble_small = {"heal", 550},
	frogmen_water_bubble_medium = {"heal", 550},
	frogmen_water_bubble_large = {"heal", 550},
	dark_troll_warlord_raise_dead = {"area", 600, false, true},
	ogre_seal_flop = {"area", 200},
}
local script = {}
do
local VERSION = "v1.1.0"
local function sha256(data)
	local k = {
		0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
		0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
		0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
		0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
		0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
		0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
		0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
		0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2,
	}
	local mask = 0xffffffff
	local function rot(x,n) return ((x>>n)|(x<<(32-n))) & mask end
	local state = {0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19}
	data=data.."\128"..string.rep("\0",(55-#data)%64)..string.pack(">I8",#data*8)
	local w={}
	for off=1,#data,64 do
		for i=1,16 do w[i]=string.unpack(">I4",data,off+4*(i-1)) end
		for i=17,64 do
			local x,y=w[i-15],w[i-2]
			w[i]=(w[i-16]+(rot(x,7)~rot(x,18)~(x>>3))+w[i-7]+(rot(y,17)~rot(y,19)~(y>>10)))&mask
		end
		local a,b,c,d,e,f,g,h=table.unpack(state)
		for i=1,64 do
			local t=h+(rot(e,6)~rot(e,11)~rot(e,25))+((e&f)~((~e)&g))+k[i]+w[i]
			local u=(rot(a,2)~rot(a,13)~rot(a,22))+((a&b)~(b&c)~(c&a))
			h,g,f,e,d,c,b,a=g,f,e,(d+t)&mask,c,b,a,(t+u)&mask
		end
		for i,v in ipairs({a,b,c,d,e,f,g,h}) do state[i]=(state[i]+v)&mask end
	end
	for i,v in ipairs(state) do state[i]=string.format("%08x",v) end
	return table.concat(state)
end

local function newer(tag)
	local function number(v)
		local a,b,c=v:match("^v(%d+)%.(%d+)%.(%d+)$")
		if not a or #a>4 or #b>4 or #c>4 then return -1 end
		return tonumber(a)*100000000+tonumber(b)*10000+tonumber(c)
	end
	return number(tag)>number(VERSION)
end

local function install(data)
	if not io or not io.open or not os or not os.rename or not os.remove then return "up_manual" end
	local path=Engine.GetCheatDirectory().."/scripts/chen_army.lua"
	local function read(file)
		local f=io.open(file,"rb")
		if not f then return nil end
		local s=f:read("a")
		f:close()
		return s
	end
	local old=read(path)
	if not old or not old:find('local VERSION = "'..VERSION..'"',1,true) then return "up_manual" end
	local temp,backup=path..".new",path..".bak"
	local f=io.open(temp,"wb")
	if not f then return "up_manual" end
	local wrote=f:write(data)
	local closed=f:close()
	if not wrote or not closed or read(temp)~=data then os.remove(temp) return "up_error" end
	if read(backup) and not os.remove(backup) then os.remove(temp) return "up_manual" end
	if not os.rename(path,backup) then os.remove(temp) return "up_manual" end
	if not os.rename(temp,path) then
		if not os.rename(backup,path) then return "up_restore" end
		os.remove(temp)
		return "up_manual"
	end
	return "up_done"
end
local update_group=army_page:Create("up_title",Enum.GroupSide.Right)
local automatic=update_group:Switch("up_auto",true)
local title="Better Chen  "..VERSION
local status=update_group:Label(title)
local pending,busy,manual,ready
local function report(key)
	status:Name("Better Chen  "..VERSION.."  |  "..L(key))
end
local function finish(key)
	busy,pending=false,nil
	ready=key=="up_done" or key=="up_restore"
	report(key)
end
local function request(url,callback)
	local sent=HTTP.Request("GET",url,{headers={["User-Agent"]="Better-Chen-Updater",["Accept"]="application/vnd.github+json"}},function(res)
		if not manual and not automatic:Get() then finish("up_off") return end
		if not res or tonumber(res.code)~=200 or type(res.response)~="string" then finish("up_network") return end
		callback(res.response)
	end)
	if not sent then finish("up_network") end
end
local function check(user)
	if busy or ready or not (user or automatic:Get()) then return end
	if not HTTP or not HTTP.Request then report("up_manual") return end
	busy,manual=true,user
	report("up_checking")
	request("https://api.github.com/repos/andreevvadia-design/Better-Chen/releases/latest",function(body)
		local tag=body:match('"tag_name"%s*:%s*"(v%d+%.%d+%.%d+)"')
		if not tag then finish("up_error") return end
		if not newer(tag) then finish("up_current") return end
		local url="https://github.com/andreevvadia-design/Better-Chen/releases/download/"..tag.."/chen_army.lua"
		local start=body:find('"name"%s*:%s*"chen_army%.lua"')
		local asset,source
		if start then asset,source=body:sub(start):match('^(.-)"browser_download_url"%s*:%s*"([^"]+)"') end
		local digest=asset and asset:match('"digest"%s*:%s*"sha256:(%x+)"')
		local size=asset and tonumber(asset:match('"size"%s*:%s*(%d+)'))
		if not digest or #digest~=64 or not size or size>1048576 or source~=url then finish("up_error") return end
		request(url,function(data)
			if #data~=size or not data:find('local VERSION = "'..tag..'"',1,true) or not data:match("return script%s*$") then finish("up_error") return end
			pending={data=data,digest=digest}
			report("up_wait")
		end)
	end)
end
update_group:Button("up_now",function() check(true) end)
function script.OnScriptsLoaded()
	check(false)
end
function script.OnUpdateEx()
	if not pending or Engine.IsInGame() then return end
	if not manual and not automatic:Get() then finish("up_off") return end
	local data=pending.data
	if not string.pack or not string.unpack then finish("up_manual") return end
	if sha256(data)~=pending.digest then finish("up_error") return end
	if load and not load(data,"chen_army.lua","t",{}) then finish("up_error") return end
	finish(install(data))
end

end
local labels, orders, visited = {}, {}, {}
local next_tick, lock, last_time = 0, 0, 0
local routes,camps,blocked = {},{},{}

local expanded,scale,font = false,0.017,nil
local reset_panel = true
group:Button("ca_restore",function()
	enabled:Set(true)
	reset_panel,expanded,drag = true,true,nil
end)
local colors = {S = Color(255,209,71,255), A = Color(108,255,164,255), B = Color(190,219,255,255), C = Color(190,190,190,255)}
local function distance(a,b)
	return math.sqrt((a.x-b.x)^2 + (a.y-b.y)^2)
end
local pos = Entity.GetAbsOrigin
local function live(u)
	return Entity.IsAlive(u) and not Entity.IsDormant(u) and not NPC.IsWaitingToSpawn(u)
end
local function hp(u)
	return Entity.GetHealth(u) / math.max(1,Entity.GetMaxHealth(u))
end
local tracks,marks = {},{}
local lane_names = {"TOP","MID","BOT"}
local paths = {
	{{-6200,-4700},{-6300,-1700},{-6300,1400},{-6200,4600},{-5400,5800},{-2400,6000},{800,6000},{4000,5800},{5300,5500}},
	{{-4900,-4400},{-3000,-2600},{-1200,-1000},{600,500},{2600,2300},{4600,4100},{5300,5000}},
	{{-4800,-6000},{-1600,-6100},{1600,-6100},{4900,-6100},{6200,-5100},{6300,-2100},{6300,1000},{6200,4000},{5500,5100}}
}
local palette = {Color(255,154,85,255),Color(113,233,255,255),Color(244,145,241,255),Color(190,245,88,255),Color(255,226,121,255),Color(172,162,255,255)}
local unit_titles = {
	kobold = "Кобольд",
	kobold_tunneler = "Землекоп",
	kobold_taskmaster = "Надсмотрщик",
	centaur_outrunner = "Кентавр",
	centaur_khan = "Кентавр-вождь",
	fel_beast = "Сквернозверь",
	polar_furbolg_champion = "Фурболг",
	polar_furbolg_ursa_warrior = "Медведь-воин",
	warpine_raider = "Налётчик",
	mud_golem = "Глиняный голем",
	mud_golem_split = "Осколок голема",
	mud_golem_split_doom = "Голем Дума",
	radigull = "Чайка",
	ogre_mauler = "Огр-громила",
	ogre_magi = "Огр-маг",
	giant_wolf = "Волк",
	alpha_wolf = "Вожак волков",
	wildkin = "Дикокрыл",
	enraged_wildkin = "Дикокрыл-вожак",
	satyr_soulstealer = "Сатир-душелов",
	satyr_hellcaller = "Сатир-мучитель",
	prowler_acolyte = "Служитель",
	prowler_shaman = "Шаман",
	eimermole = "Крот",
	eimermole_foreman = "Крот-бригадир",
	odobenus_footman = "Морж-воин",
	odobenus_frostmage = "Морж-маг",
	rock_golem = "Каменный голем",
	granite_golem = "Гранитный голем",
	ice_shaman = "Ледяной шаман",
	frostbitten_golem = "Ледяной голем",
	big_thunder_lizard = "Громоящер",
	ogre_seal = "Морской огр",
	ogre_seal_pup = "Детёныш огра",
	small_thunder_lizard = "Малый ящер",
	gnoll_assassin = "Гнолл",
	ghost = "Призрак",
	dark_troll = "Тёмный тролль",
	dark_troll_warlord = "Вождь троллей",
	satyr_trickster = "Сатир-плут",
	forest_troll_berserker = "Тролль-берсерк",
	forest_troll_high_priest = "Тролль-жрец",
	harpy_scout = "Гарпия-разведчик",
	harpy_storm = "Гарпия грозы",
	black_drake = "Дракончик",
	black_dragon = "Чёрный дракон",
	tadpole = "Головастик",
	froglet = "Лягушонок",
	grown_frog = "Лягушка",
	ancient_frog = "Древняя жаба",
	froglet_mage = "Лягушонок-маг",
	grown_frog_mage = "Лягушка-маг",
	ancient_frog_mage = "Древний маг",
}
local function update_tracks(army)
	local used,alive = {},{}
	for _,u in ipairs(army) do
		local id = Entity.GetIndex(u)
		if tracks[id] then
			alive[id] = tracks[id]
			used[tracks[id].slot] = true
		end
	end
	tracks,marks = alive,{}
	for _,u in ipairs(army) do
		local id = Entity.GetIndex(u)
		local slot = 1
		while used[slot] do slot = slot+1 end
		if not tracks[id] then
			tracks[id] = {slot=slot,id=id,color=palette[1+(slot-1)%#palette]}
			used[slot] = true
		end
		local m = tracks[id]
		m.point,m.goal,m.status = pos(u),nil,"-"
		local unit_name = NPC.GetUnitName(u):gsub("^npc_dota_neutral_",""):gsub("_gold$","")
		m.name = L("ca_lang")=="ru" and unit_titles[unit_name] or unit_name:gsub("_"," "):gsub("^%l",string.upper):sub(1,16)
		m.hp = math.floor(hp(u)*100)
		marks[#marks+1] = m
	end
	table.sort(marks,function(a,b) return a.slot<b.slot end)
end

local function nearest(list, origin, limit)
	local found
	for _,u in ipairs(list) do
		local d = distance(pos(u),origin)
		if d < limit then found,limit = u,d end
	end
	return found
end
local river = {{-8,-4},{37,40},{77,63},{108,108},{141,130},{154,161},{201,189},{222,224},{254,246},{276,287},{323,314},{363,360}}
local function camp_side(center)
	local x,y = 176+center.x*scale,176-center.y*scale
	for i=2,#river do
		local a,b = river[i-1],river[i]
		if x<=b[1] then
			local bank = a[2]+(x-a[1])*(b[2]-a[2])/(b[1]-a[1])
			return y>=bank and 1 or 2
		end
	end
	return 2
end
local function scan_camps()
	local list = {}
	for _,camp in ipairs(Camps.GetAll()) do
		local box = Camp.GetCampBox(camp)
		local a,b = box.min,box.max
		local center = Vector((a.x+b.x)/2,(a.y+b.y)/2,(a.z+b.z)/2)
		list[#list+1] = {hx=math.abs(a.x-b.x)/2,hy=math.abs(a.y-b.y)/2,center=center,id=Entity.GetIndex(camp),units={}}
	end
	table.sort(list,function(a,b)
		if a.center.y == b.center.y then return a.center.x < b.center.x end
		return a.center.y > b.center.y
	end)
	camps = list
	local extent = 8000
	for _,c in ipairs(list) do extent = math.max(extent,math.abs(c.center.x),math.abs(c.center.y)) end
	scale = 162/extent
	for _,c in ipairs(list) do c.side=camp_side(c.center) end
end

local function support(kind,u,allies,range)
	local choice,score
	for _,ally in ipairs(allies) do
		if Entity.IsAlive(ally) and NPC.IsEntityInRange(u,ally,range) then
			local value = hp(ally)
			if kind == "haste" then value = NPC.IsAttacking(ally) and -Entity.GetMaxHealth(ally) or 2 end
			if kind == "armor" and NPC.HasModifier(ally,"modifier_ogre_magi_frost_armor") then value = 2 end
			if value < (score or (kind == "heal" and 0.8 or 1.1)) then choice,score = ally,value end
		end
	end
	return choice
end
local farm_extra = {
	giant_wolf_intimidate=true, kobold_disarm=true, fel_beast_haunt=true,
	mud_golem_hurl_boulder=true, ogre_seal_flop=true, enraged_wildkin_tornado=true,
	radigull_eggstremism=true, dark_troll_warlord_ensnare=true
}
local function cast(u,a,target,allies,now,farming)
	local name = Ability.GetName(a)
	if not farming and spell_filter and spell_filter[name] and not spell_filter[name]:Get(name) then return false end
	local rule = spells[Ability.GetName(a)]
	if not rule or (farming and not rule[4] and not farm_extra[Ability.GetName(a)]) or Ability.IsHidden(a) or Ability.GetLevel(a)<1 or not Ability.IsCastable(a,NPC.GetMana(u)) then return false end
	local kind,range,cc = rule[1],rule[2],rule[3]
	local actual = Ability.GetCastRange(a)
	if actual > 0 and kind ~= "area" then range = actual end
	if kind == "heal" or kind == "armor" or kind == "haste" then
		local ally = support(kind,u,allies,range)
		if not ally then return false end
		Ability.CastTarget(a,ally)
	else
		if not target or not NPC.IsEntityInRange(u,target,range) or NPC.HasState(target,Enum.ModifierState.MODIFIER_STATE_MAGIC_IMMUNE) then return false end
		if cc and ((not farming and now < lock) or NPC.IsStunned(target) or NPC.HasState(target,Enum.ModifierState.MODIFIER_STATE_ROOTED)) then return false end
		if kind == "area" then Ability.CastNoTarget(a)
		elseif kind == "point" then Ability.CastPosition(a,pos(target))
		else Ability.CastTarget(a,target) end
		if ccming then lock = now + 0.85 end
	end
	return true
end
local function send_move(player,u,goal,now)
	Player.PrepareUnitOrders(player,Enum.UnitOrder.DOTA_UNIT_ORDER_MOVE_TO_POSITION,nil,goal,nil,Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY,u)
	orders[Entity.GetIndex(u)] = {goal=goal,retry=now+1.25}
end
local function recover(player,u,hero,now)
	local m = tracks[Entity.GetIndex(u)]
	if m.safe and hp(u)>=0.95 then
		m.safe,m.step,orders[m.id]=nil,nil,nil
	end
	if not m.safe and hp(u)>=0.28 then return false end
	if not m.safe then
		local sign = Entity.GetTeamNum(hero)==Enum.TeamNum.TEAM_RADIANT and -1 or 1
		m.safe = fountain or Vector(7100*sign,6600*sign,256)
	end
	m.goal,m.status = m.safe,"HP"
	local state = orders[m.id]
	if distance(m.point,m.safe)>350 and (not state or state.goal~=m.safe or now>=state.retry) then send_move(player,u,m.safe,now) end
	return true
end
local function command(player,u,target,goal,allies,now,farming)
	local id = Entity.GetIndex(u)
	local state = orders[id] or {}
	if now < (state.busy or 0) or NPC.IsStunned(u) or NPC.IsChannellingAbility(u) then return end
	do
		for i=0,5 do
			local a = NPC.GetAbilityByIndex(u,i)
			if a and Ability.IsInAbilityPhase(a) then return end
		end
		if target and not NPC.IsSilenced(u) and not (farming and NPC.IsTower(target)) then
			for i=0,5 do
				local a = NPC.GetAbilityByIndex(u,i)
				if a and cast(u,a,target,allies,now,farming) then
					orders[id] = {busy=now+0.9}
					return
				end
			end
		end
	end
	if target then
		local enemy = Entity.GetIndex(target)
		if state.enemy == enemy and (NPC.IsAttacking(u) or now < state.retry) then return end
		Player.AttackTarget(player,u,target)
		orders[id] = {enemy=enemy,retry=now+1.3}
	elseif goal and (not state.goal or distance(state.goal,goal)>180 or now >= state.retry) then
		send_move(player,u,goal,now)
	end
end

local function split_push(player,army,allies,enemies,now)
	local dir = Entity.GetTeamNum(allies[1])==Enum.TeamNum.TEAM_RADIANT and 1 or -1
	for _,u in ipairs(army) do
		local m = tracks[Entity.GetIndex(u)]
		if not recover(player,u,allies[1],now) then
			if not m.step then
				local score = math.huge
				for j,v in ipairs(paths[m.lane]) do
					local d = distance(m.point,Vector(v[1],v[2],0))
					if d<score then score,m.step=d,j end
				end
			end
			local path = paths[m.lane]
			local v = path[m.step]
			local goal = Vector(v[1],v[2],128)
			if distance(m.point,goal)<420 and path[m.step+dir] then
				m.step = m.step+dir
				v = path[m.step]
				goal = Vector(v[1],v[2],128)
			end
			local target = nearest(enemies,m.point,850)
			m.goal,m.status = target and pos(target) or goal,lane_names[m.lane]
			command(player,u,target,goal,allies,now,true)
		end
	end
end

local function pull_point(c)
	local center = c.center
	local best_point,score = nil,math.huge
	for i=0,11 do
		local angle = math.pi*i/6
		local dx,dy = math.cos(angle),math.sin(angle)
		local radius = math.min(c.hx/math.max(0.001,math.abs(dx)),c.hy/math.max(0.001,math.abs(dy)))+820
		local p = Vector(center.x+radius*dx,center.y+radius*dy,center.z)
		if GridNav.IsTraversable(p) then
			local cost = radius + (GridNav.IsTraversableFromTo(center,p) and 0 or 1500)
			for _,other in ipairs(camps) do
				if other~=c and distance(other.center,p)<680 then cost=cost+2000 end
			end
			if cost<score then score,best_point=cost,p end
		end
	end
	return best_point
end

local function stack_camp(player,u,c,route,now)
	if not stacking:Get() then route.pull=nil return false end
	local t = GameRules.GetDOTATime()
	local second = t%60
	local start = stack_time:Get()
	local m = tracks[Entity.GetIndex(u)]
	if route.pull and t>=route.finish then
		route.pull=nil
		route.engaged=false
		orders[m.id]=nil
		return false
	end
	if not route.pull then
		if t<0 or second<start-3 or second>start+0.65 or distance(m.point,c.center)>750 then return false end
		route.pull=pull_point(c)
		if not route.pull then return false end
		route.finish=t-second+61.2
		route.hit=nil
		route.moving=nil
		route.expires=now+28
	end
	m.status="S"..c.number
	if not route.hit and second<start and second>3 and #c.units>0 then
		if NPC.IsAttacking(u) then Player.HoldPosition(player,u) end
		return true
	end
	local target = nearest(c.units,m.point,950)
	if not route.hit and target and second>=start and second<start+1 then
		Player.AttackTarget(player,u,target)
		route.hit=now+math.min(1.65,0.55+math.max(0,distance(m.point,pos(target))-NPC.GetAttackRange(u))/math.max(100,NPC.GetMoveSpeed(u)))
		return true
	end
	if route.hit and now<route.hit then return true end
	if not route.moving or now>=route.moving then
		send_move(player,u,route.pull,now)
		route.moving=now+1.4
	end
	return true
end

local function split_farm(player,army,wild,allies,now)
	local active,by_id = {},{}
	for i,c in ipairs(camps) do
		c.number = i
		c.units,c.owner = {},nil
		by_id[c.id] = c
	end
	for _,mob in ipairs(wild) do
		local origin = pos(mob)
		local closest,limit = nil,720
		for _,c in ipairs(camps) do
			local d = distance(origin,c.center)
			if d < limit then closest,limit = c,d end
		end
		if closest then
			closest.units[#closest.units+1] = mob
			visited[closest.id] = nil
		end
	end
	for _,u in ipairs(army) do
		local id = Entity.GetIndex(u)
		local route = routes[id]
		local c = route and by_id[route.key]
		if c and not blocked[c.id] and hp(u)>=0.28 and not tracks[id].safe then
			if route.pull then
				route.expires=now+25
			elseif #c.units>0 and distance(pos(u),c.center)<1100 then
				route.engaged = true
				route.expires = now+20
			elseif now >= route.expires or (route.engaged or distance(pos(u),c.center)<230) and #c.units==0 then
				visited[c.id] = now+30
				c = nil
			end
			if c then
				active[id] = route
				c.owner = id
			end
		end
	end
	routes = active
	for _,u in ipairs(army) do
		local id = Entity.GetIndex(u)
		if not recover(player,u,allies[1],now) then
			local route = routes[id]
			local c = route and by_id[route.key]
			if not c then
				local score = math.huge
				for _,candidate in ipairs(camps) do
					local key = candidate.id
					if not blocked[key] and not candidate.owner and (visited[key] or 0)<=now then
						local d = distance(pos(u),candidate.center)
						if #candidate.units>0 then d = d-500 end
						if d<score then score,c = d,candidate end
					end
				end
				if c then
					c.owner = id
					routes[id] = {key=c.id,expires=now+20+distance(pos(u),c.center)/240}
				end
			end
			if c then
				local target = nearest(c.units,pos(u),1050)
				local m = tracks[id]
				m.goal,m.status = c.center,"#"..c.number
				if target then
					for _,mob in ipairs(c.units) do
						if distance(pos(u),pos(mob))<800 and Entity.GetHealth(mob)>Entity.GetHealth(target) then target=mob end
					end
				end
				if not stack_camp(player,u,c,routes[id],now) then command(player,u,target,c.center,allies,now,true) end
			elseif not orders[id] or not orders[id].idle then
				Player.HoldPosition(player,u)
				orders[id] = {idle=true}
			end
		end
	end
end

local candidates,next_scan,scan_lanes = {},0,false
local function refresh_units(hero,now,lanes)
	if now<next_scan and lanes==scan_lanes then return end
	candidates,scan_lanes,next_scan = {},lanes,now+0.55
	for _,u in ipairs(NPCs.GetAll()) do
		local name = NPC.GetUnitName(u)
		if name=="ent_dota_fountain" and Entity.IsSameTeam(hero,u) then fountain=pos(u) end
		local short = name and name:match("^npc_dota_neutral_(.+)")
		if short or lanes and (NPC.IsLaneCreep(u) or NPC.IsTower(u)) then
			candidates[#candidates+1] = {unit=u,neutral=short,profile=short and profiles[(short:gsub("_gold$",""))]}
		end
	end
end
local in_combo = false
function script.OnUpdate()
	if not enabled:Get() then army_control(false) in_combo=false labels,orders,routes,farm,drag = {},{},{},false,nil return end
	local native = native_active()
	local held = native or (combo:IsDown() and not Input.IsInputCaptured())
	if held~=in_combo then
		if not held then
			for _,m in ipairs(marks) do m.step=nil end
		end
		in_combo=held
		next_tick,next_scan,lock,orders=0,0,0,{}
		for _,route in pairs(routes) do route.pull,route.engaged=nil,false end
	end
	if not held then army_control(false) end
	local now = GameRules.GetGameTime()
	if now < last_time then next_tick,lock,orders,visited,routes,labels = now,0,{},{},{},{} end
	last_time = now
	if now < next_tick or GameRules.IsPaused() then return end
	next_tick = now + (held and 0.08 or farm and 0.13 or 0.25)
	labels = {}
	local hero,player = Heroes.GetLocal(),Players.GetLocal()
	if not hero or not player or NPC.GetUnitName(hero) ~= "npc_dota_hero_chen" then army_control(false) return end
	army_control(native)
	local farming = farm and not held
	local army,wild,allies,enemies_lane = {},{},{hero},{}
	local pid = Player.GetPlayerID(player)
	local lang = L("ca_lang") == "ru" and 3 or 2
	local rank = farming and 2 or 1
	local lanes = false
	if farming then
		for _,m in ipairs(marks) do if m.lane then lanes=true break end end
	end
	refresh_units(hero,now,lanes)
	for _,entry in ipairs(candidates) do
		local u,short = entry.unit,entry.neutral
		if not NPCs.Contains(u) then goto skip_unit end
		if lanes and not short and live(u) and not Entity.IsSameTeam(hero,u) and NPC.IsVisible(u) and not NPC.HasState(u,Enum.ModifierState.MODIFIER_STATE_INVULNERABLE) then
			enemies_lane[#enemies_lane+1] = u
		end
		if short and live(u) then
			local profile = entry.profile
			if Entity.IsSameTeam(hero,u) and NPC.IsControllableByPlayer(u,pid) then
				army[#army+1],allies[#allies+1] = u,u
			elseif Entity.GetTeamNum(u) == Enum.TeamNum.TEAM_NEUTRAL and NPC.IsVisible(u) then
				if not NPC.IsAncient(u) or ancient:Get() then wild[#wild+1] = u end
				if tags:Get() and profile then
					local tier = profile[1]:sub(rank,rank)
					if tier == "S" or not best:Get() then
						local p = pos(u)
						labels[#labels+1] = {Vector(p.x,p.y,p.z+NPC.GetHealthBarOffset(u)+30),tier.." "..profile[lang],tier}
					end
				end
			end
		end
		::skip_unit::
	end
	count = #army
	update_tracks(army)
	if #camps==0 and (expanded or farming) then scan_camps() end
	if stop then
		for _,u in ipairs(army) do
			if orders[Entity.GetIndex(u)] and not held then Player.HoldPosition(player,u) end
		end
		orders,routes,stop = {},{},false
	end
	if #army == 0 then routes = {} return end
	local target,goal
	if held then
		for _,m in ipairs(marks) do m.status="COMBO" end
		local enemies = {}
		for _,h in ipairs(Heroes.GetAll()) do
			if not Entity.IsSameTeam(h,hero) and live(h) and NPC.IsVisible(h) and not NPC.HasState(h,Enum.ModifierState.MODIFIER_STATE_INVULNERABLE) then
				enemies[#enemies+1] = h
			end
		end
		target = nearest(enemies,Input.GetWorldCursorPos(),native and native_radius and native_radius:Get() or 425)
		if not target then return end
	elseif farming then
		local jungle,pushing = {},{}
		for _,u in ipairs(army) do
			local list = tracks[Entity.GetIndex(u)].lane and pushing or jungle
			list[#list+1] = u
		end
		split_farm(player,jungle,wild,allies,now)
		split_push(player,pushing,allies,enemies_lane,now)
		return
	else
		routes = {}
		return
	end
	for _,u in ipairs(army) do
		if not recover(player,u,hero,now) then
			tracks[Entity.GetIndex(u)].goal=pos(target)
			command(player,u,target,goal,allies,now,farming)
		end
	end
end

function script.OnGameEnd()
	army_control(false)
	in_combo=false
	candidates,next_scan,scan_lanes = {},0,false
	fountain = nil
	farm,stop,drag,pressed,count = false,false,nil,false,0
	labels,orders,visited,routes = {},{},{},{}
	camps,blocked,expanded,tracks,marks = {},{},false,{},{}
	next_tick,lock,last_time = 0,0,0
end

local terrain, badges
local function load_map()
	if terrain then return end
	terrain = Render.LoadSvgString([=[<svg xmlns="http://www.w3.org/2000/svg" width="352" height="352" viewBox="0 0 352 352">
<rect width="352" height="352" fill="#213f33"/>
<path d="M0 0H352V352L263 274 210 203 134 122Z" fill="#422e36"/>
<circle cx="0" cy="63" r="22" fill="#30513c" opacity=".45"/>
<circle cx="145" cy="186" r="22" fill="#30513c" opacity=".45"/>
<circle cx="276" cy="176" r="15" fill="#51373c" opacity=".45"/>
<circle cx="340" cy="60" r="21" fill="#51373c" opacity=".45"/>
<circle cx="73" cy="88" r="15" fill="#30513c" opacity=".45"/>
<circle cx="53" cy="194" r="22" fill="#30513c" opacity=".45"/>
<circle cx="56" cy="78" r="11" fill="#30513c" opacity=".45"/>
<circle cx="166" cy="156" r="12" fill="#51373c" opacity=".45"/>
<circle cx="27" cy="285" r="10" fill="#30513c" opacity=".45"/>
<circle cx="152" cy="59" r="8" fill="#51373c" opacity=".45"/>
<circle cx="341" cy="264" r="9" fill="#51373c" opacity=".45"/>
<circle cx="295" cy="189" r="11" fill="#51373c" opacity=".45"/>
<circle cx="286" cy="13" r="21" fill="#51373c" opacity=".45"/>
<circle cx="329" cy="135" r="21" fill="#51373c" opacity=".45"/>
<circle cx="312" cy="233" r="6" fill="#51373c" opacity=".45"/>
<circle cx="331" cy="243" r="20" fill="#51373c" opacity=".45"/>
<circle cx="191" cy="238" r="9" fill="#30513c" opacity=".45"/>
<circle cx="267" cy="86" r="20" fill="#51373c" opacity=".45"/>
<circle cx="66" cy="169" r="20" fill="#30513c" opacity=".45"/>
<circle cx="144" cy="293" r="12" fill="#30513c" opacity=".45"/>
<circle cx="95" cy="19" r="14" fill="#51373c" opacity=".45"/>
<circle cx="84" cy="125" r="19" fill="#30513c" opacity=".45"/>
<circle cx="258" cy="56" r="15" fill="#51373c" opacity=".45"/>
<circle cx="25" cy="206" r="8" fill="#30513c" opacity=".45"/>
<circle cx="28" cy="140" r="7" fill="#30513c" opacity=".45"/>
<circle cx="44" cy="260" r="7" fill="#30513c" opacity=".45"/>
<circle cx="234" cy="258" r="20" fill="#30513c" opacity=".45"/>
<circle cx="147" cy="335" r="17" fill="#30513c" opacity=".45"/>
<circle cx="279" cy="152" r="15" fill="#51373c" opacity=".45"/>
<circle cx="79" cy="328" r="9" fill="#30513c" opacity=".45"/>
<circle cx="240" cy="238" r="7" fill="#51373c" opacity=".45"/>
<circle cx="46" cy="248" r="5" fill="#30513c" opacity=".45"/>
<circle cx="241" cy="178" r="6" fill="#51373c" opacity=".45"/>
<circle cx="32" cy="31" r="15" fill="#51373c" opacity=".45"/>
<circle cx="115" cy="328" r="22" fill="#30513c" opacity=".45"/>
<circle cx="110" cy="244" r="5" fill="#30513c" opacity=".45"/>
<circle cx="259" cy="110" r="14" fill="#51373c" opacity=".45"/>
<circle cx="14" cy="75" r="15" fill="#30513c" opacity=".45"/>
<circle cx="301" cy="200" r="17" fill="#51373c" opacity=".45"/>
<circle cx="59" cy="320" r="4" fill="#30513c" opacity=".45"/>
<circle cx="67" cy="272" r="11" fill="#30513c" opacity=".45"/>
<circle cx="337" cy="107" r="10" fill="#51373c" opacity=".45"/>
<circle cx="127" cy="179" r="9" fill="#30513c" opacity=".45"/>
<circle cx="20" cy="35" r="8" fill="#30513c" opacity=".45"/>
<circle cx="172" cy="283" r="13" fill="#30513c" opacity=".45"/>
<circle cx="242" cy="164" r="6" fill="#51373c" opacity=".45"/>
<circle cx="78" cy="2" r="15" fill="#51373c" opacity=".45"/>
<circle cx="181" cy="142" r="8" fill="#51373c" opacity=".45"/>
<circle cx="333" cy="97" r="12" fill="#51373c" opacity=".45"/>
<circle cx="169" cy="4" r="5" fill="#51373c" opacity=".45"/>
<circle cx="26" cy="75" r="14" fill="#30513c" opacity=".45"/>
<circle cx="200" cy="94" r="12" fill="#51373c" opacity=".45"/>
<circle cx="206" cy="36" r="13" fill="#51373c" opacity=".45"/>
<circle cx="273" cy="170" r="16" fill="#51373c" opacity=".45"/>
<circle cx="311" cy="351" r="13" fill="#30513c" opacity=".45"/>
<circle cx="318" cy="161" r="13" fill="#51373c" opacity=".45"/>
<circle cx="190" cy="164" r="6" fill="#51373c" opacity=".45"/>
<circle cx="329" cy="118" r="23" fill="#51373c" opacity=".45"/>
<circle cx="260" cy="329" r="6" fill="#30513c" opacity=".45"/>
<circle cx="217" cy="115" r="4" fill="#51373c" opacity=".45"/>
<circle cx="348" cy="222" r="14" fill="#51373c" opacity=".45"/>
<circle cx="209" cy="53" r="13" fill="#51373c" opacity=".45"/>
<circle cx="207" cy="280" r="19" fill="#30513c" opacity=".45"/>
<circle cx="311" cy="339" r="8" fill="#30513c" opacity=".45"/>
<circle cx="298" cy="197" r="23" fill="#51373c" opacity=".45"/>
<circle cx="301" cy="6" r="20" fill="#51373c" opacity=".45"/>
<circle cx="13" cy="154" r="18" fill="#30513c" opacity=".45"/>
<circle cx="130" cy="147" r="11" fill="#30513c" opacity=".45"/>
<circle cx="248" cy="206" r="6" fill="#51373c" opacity=".45"/>
<circle cx="96" cy="254" r="22" fill="#30513c" opacity=".45"/>
<circle cx="329" cy="287" r="6" fill="#51373c" opacity=".45"/>
<circle cx="267" cy="323" r="4" fill="#30513c" opacity=".45"/>
<circle cx="171" cy="318" r="8" fill="#30513c" opacity=".45"/>
<circle cx="122" cy="345" r="15" fill="#30513c" opacity=".45"/>
<circle cx="348" cy="6" r="19" fill="#51373c" opacity=".45"/>
<circle cx="49" cy="43" r="21" fill="#51373c" opacity=".45"/>
<circle cx="191" cy="262" r="14" fill="#30513c" opacity=".45"/>
<circle cx="166" cy="318" r="6" fill="#30513c" opacity=".45"/>
<circle cx="138" cy="243" r="14" fill="#30513c" opacity=".45"/>
<circle cx="303" cy="293" r="10" fill="#51373c" opacity=".45"/>
<circle cx="149" cy="30" r="14" fill="#51373c" opacity=".45"/>
<circle cx="76" cy="321" r="4" fill="#30513c" opacity=".45"/>
<circle cx="313" cy="314" r="15" fill="#30513c" opacity=".45"/>
<circle cx="285" cy="25" r="6" fill="#51373c" opacity=".45"/>
<circle cx="43" cy="162" r="9" fill="#30513c" opacity=".45"/>
<circle cx="133" cy="333" r="18" fill="#30513c" opacity=".45"/>
<circle cx="87" cy="309" r="7" fill="#30513c" opacity=".45"/>
<circle cx="327" cy="221" r="5" fill="#51373c" opacity=".45"/>
<circle cx="342" cy="153" r="10" fill="#51373c" opacity=".45"/>
<circle cx="93" cy="341" r="20" fill="#30513c" opacity=".45"/>
<circle cx="40" cy="192" r="23" fill="#30513c" opacity=".45"/>
<circle cx="39" cy="48" r="22" fill="#30513c" opacity=".45"/>
<circle cx="195" cy="146" r="23" fill="#51373c" opacity=".45"/>
<circle cx="248" cy="302" r="11" fill="#30513c" opacity=".45"/>
<circle cx="209" cy="330" r="4" fill="#30513c" opacity=".45"/>
<circle cx="290" cy="275" r="23" fill="#51373c" opacity=".45"/>
<circle cx="325" cy="266" r="21" fill="#51373c" opacity=".45"/>
<circle cx="141" cy="181" r="16" fill="#30513c" opacity=".45"/>
<circle cx="257" cy="176" r="23" fill="#51373c" opacity=".45"/>
<circle cx="24" cy="214" r="19" fill="#30513c" opacity=".45"/>
<path fill="#2d202b" d="M224 215l-4 8h8z
M331 204l-4 8h8z
M324 73l-4 8h8z
M280 251l-4 8h8z
M193 164l-4 8h8z
M315 305l-4 8h8z
M227 4l-4 8h8z
M294 189l-4 8h8z
M168 81l-4 8h8z
M221 62l-4 8h8z
M230 72l-4 8h8z
M234 225l-4 8h8z
M214 122l-4 8h8z
M148 101l-4 8h8z
M221 107l-4 8h8z
M350 295l-4 8h8z
M256 30l-4 8h8z
M279 112l-4 8h8z
M128 20l-4 8h8z
M224 162l-4 8h8z
M337 200l-4 8h8z
M341 292l-4 8h8z
M326 272l-4 8h8z
M329 192l-4 8h8z
M158 36l-4 8h8z
M137 53l-4 8h8z
M323 171l-4 8h8z
M198 23l-4 8h8z
M275 258l-4 8h8z
M251 71l-4 8h8z
M154 79l-4 8h8z
M132 24l-4 8h8z
M254 55l-4 8h8z
M259 172l-4 8h8z
M317 30l-4 8h8z
M330 68l-4 8h8z
M345 97l-4 8h8z
M263 226l-4 8h8z
M253 43l-4 8h8z
M278 225l-4 8h8z
M311 270l-4 8h8z
M174 55l-4 8h8z
M126 93l-4 8h8z
M296 242l-4 8h8z
M302 149l-4 8h8z
M195 136l-4 8h8z
M149 72l-4 8h8z
M334 13l-4 8h8z
M163 67l-4 8h8z
M187 166l-4 8h8z
M298 148l-4 8h8z
M90 28l-4 8h8z
M288 206l-4 8h8z
M238 126l-4 8h8z
M229 82l-4 8h8z
M260 242l-4 8h8z
M180 117l-4 8h8z
M317 26l-4 8h8z
M300 12l-4 8h8z
M320 216l-4 8h8z
M93 80l-4 8h8z
M345 183l-4 8h8z
M151 30l-4 8h8z
M339 193l-4 8h8z
M153 139l-4 8h8z
M178 171l-4 8h8z
M313 127l-4 8h8z
M298 260l-4 8h8z
M342 242l-4 8h8z
M203 33l-4 8h8z
M301 122l-4 8h8z
M100 43l-4 8h8z
M295 69l-4 8h8z
M239 214l-4 8h8z
M325 70l-4 8h8z
M237 74l-4 8h8z
M340 225l-4 8h8z
M115 88l-4 8h8z
M248 232l-4 8h8z
M339 103l-4 8h8z
M214 160l-4 8h8z
M205 93l-4 8h8z
M284 266l-4 8h8z
M283 216l-4 8h8z
M104 92l-4 8h8z
M265 28l-4 8h8z
M203 84l-4 8h8z
M276 179l-4 8h8z
M23 0l-4 8h8z
M214 128l-4 8h8z
M324 16l-4 8h8z
M346 174l-4 8h8z
M316 107l-4 8h8z
M152 99l-4 8h8z
M337 314l-4 8h8z
M122 75l-4 8h8z
M154 109l-4 8h8z
M159 58l-4 8h8z
M339 257l-4 8h8z
M248 9l-4 8h8z
M169 159l-4 8h8z
M181 88l-4 8h8z
M302 172l-4 8h8z
M108 67l-4 8h8z
M289 1l-4 8h8z
M306 113l-4 8h8z
M236 225l-4 8h8z
M325 47l-4 8h8z
M208 42l-4 8h8z
M305 221l-4 8h8z
M108 52l-4 8h8z
M119 43l-4 8h8z
M242 88l-4 8h8z
M189 65l-4 8h8z
M295 176l-4 8h8z
M66 1l-4 8h8z
M334 221l-4 8h8z
M244 59l-4 8h8z
M248 38l-4 8h8z
M325 139l-4 8h8z
M251 2l-4 8h8z
M282 81l-4 8h8z
M344 33l-4 8h8z
M333 64l-4 8h8z
M305 303l-4 8h8z
M231 212l-4 8h8z
M233 113l-4 8h8z
M205 110l-4 8h8z
M121 43l-4 8h8z
M71 18l-4 8h8z
M283 93l-4 8h8z
M70 1l-4 8h8z
M319 151l-4 8h8z
M342 158l-4 8h8z
M31 11l-4 8h8z
M270 202l-4 8h8z
M264 14l-4 8h8z
M216 72l-4 8h8z
M182 128l-4 8h8z
M326 51l-4 8h8z
M53 13l-4 8h8z
M290 105l-4 8h8z
M303 189l-4 8h8z
M206 11l-4 8h8z
M63 4l-4 8h8z
M212 182l-4 8h8z
M113 99l-4 8h8z
M319 42l-4 8h8z
M301 8l-4 8h8z
M256 26l-4 8h8z
M241 92l-4 8h8z
M345 187l-4 8h8z
M279 189l-4 8h8z
M105 20l-4 8h8z
M348 119l-4 8h8z
M122 60l-4 8h8z
M341 321l-4 8h8z
M349 177l-4 8h8z
M201 184l-4 8h8z
M54 29l-4 8h8z
M317 225l-4 8h8z
M93 15l-4 8h8z
M315 175l-4 8h8z
M78 58l-4 8h8z
M320 73l-4 8h8z
M252 105l-4 8h8z
M293 177l-4 8h8z
M175 2l-4 8h8z
M278 114l-4 8h8z
M234 58l-4 8h8z
M297 32l-4 8h8z
M349 277l-4 8h8z
M320 144l-4 8h8z
M320 10l-4 8h8z
M220 132l-4 8h8z
M280 139l-4 8h8z
M176 132l-4 8h8z
M77 61l-4 8h8z
M215 125l-4 8h8z
M317 132l-4 8h8z
M200 132l-4 8h8z
M326 10l-4 8h8z
M174 17l-4 8h8z
M222 90l-4 8h8z
M303 86l-4 8h8z
M69 30l-4 8h8z
M312 185l-4 8h8z
M237 43l-4 8h8z
M265 198l-4 8h8z
M312 64l-4 8h8z
M263 137l-4 8h8z
M316 162l-4 8h8z
M338 161l-4 8h8z
M326 281l-4 8h8z
M276 14l-4 8h8z
M92 16l-4 8h8z
M274 19l-4 8h8z
M217 145l-4 8h8z
M219 0l-4 8h8z
M297 95l-4 8h8z
M101 36l-4 8h8z
M237 109l-4 8h8z
M210 73l-4 8h8z
M344 294l-4 8h8z
M292 291l-4 8h8z
M234 120l-4 8h8z
M307 86l-4 8h8z
M191 12l-4 8h8z
M215 138l-4 8h8z
M277 98l-4 8h8z
M341 331l-4 8h8z
M193 106l-4 8h8z
M324 120l-4 8h8z
M237 186l-4 8h8z
M221 18l-4 8h8z
M348 99l-4 8h8z
M295 171l-4 8h8z
M338 139l-4 8h8z
M333 110l-4 8h8z
M255 157l-4 8h8z
M103 44l-4 8h8z
M183 47l-4 8h8z
M210 145l-4 8h8z
M230 191l-4 8h8z
M220 105l-4 8h8z
M131 5l-4 8h8z
M68 28l-4 8h8z
M268 56l-4 8h8z
M285 264l-4 8h8z
M150 91l-4 8h8z
M306 69l-4 8h8z"/>
<path fill="#77494a" d="M224 215l-3 5h6z
M331 204l-3 5h6z
M324 73l-3 5h6z
M280 251l-3 5h6z
M193 164l-3 5h6z
M315 305l-3 5h6z
M227 4l-3 5h6z
M294 189l-3 5h6z
M168 81l-3 5h6z
M221 62l-3 5h6z
M230 72l-3 5h6z
M234 225l-3 5h6z
M214 122l-3 5h6z
M148 101l-3 5h6z
M221 107l-3 5h6z
M350 295l-3 5h6z
M256 30l-3 5h6z
M279 112l-3 5h6z
M128 20l-3 5h6z
M224 162l-3 5h6z
M337 200l-3 5h6z
M341 292l-3 5h6z
M326 272l-3 5h6z
M329 192l-3 5h6z
M158 36l-3 5h6z
M137 53l-3 5h6z
M323 171l-3 5h6z
M198 23l-3 5h6z
M275 258l-3 5h6z
M251 71l-3 5h6z
M154 79l-3 5h6z
M132 24l-3 5h6z
M254 55l-3 5h6z
M259 172l-3 5h6z
M317 30l-3 5h6z
M330 68l-3 5h6z
M345 97l-3 5h6z
M263 226l-3 5h6z
M253 43l-3 5h6z
M278 225l-3 5h6z
M311 270l-3 5h6z
M174 55l-3 5h6z
M126 93l-3 5h6z
M296 242l-3 5h6z
M302 149l-3 5h6z
M195 136l-3 5h6z
M149 72l-3 5h6z
M334 13l-3 5h6z
M163 67l-3 5h6z
M187 166l-3 5h6z
M298 148l-3 5h6z
M90 28l-3 5h6z
M288 206l-3 5h6z
M238 126l-3 5h6z
M229 82l-3 5h6z
M260 242l-3 5h6z
M180 117l-3 5h6z
M317 26l-3 5h6z
M300 12l-3 5h6z
M320 216l-3 5h6z
M93 80l-3 5h6z
M345 183l-3 5h6z
M151 30l-3 5h6z
M339 193l-3 5h6z
M153 139l-3 5h6z
M178 171l-3 5h6z
M313 127l-3 5h6z
M298 260l-3 5h6z
M342 242l-3 5h6z
M203 33l-3 5h6z
M301 122l-3 5h6z
M100 43l-3 5h6z
M295 69l-3 5h6z
M239 214l-3 5h6z
M325 70l-3 5h6z
M237 74l-3 5h6z
M340 225l-3 5h6z
M115 88l-3 5h6z
M248 232l-3 5h6z
M339 103l-3 5h6z
M214 160l-3 5h6z
M205 93l-3 5h6z
M284 266l-3 5h6z
M283 216l-3 5h6z
M104 92l-3 5h6z
M265 28l-3 5h6z
M203 84l-3 5h6z
M276 179l-3 5h6z
M23 0l-3 5h6z
M214 128l-3 5h6z
M324 16l-3 5h6z
M346 174l-3 5h6z
M316 107l-3 5h6z
M152 99l-3 5h6z
M337 314l-3 5h6z
M122 75l-3 5h6z
M154 109l-3 5h6z
M159 58l-3 5h6z
M339 257l-3 5h6z
M248 9l-3 5h6z
M169 159l-3 5h6z
M181 88l-3 5h6z
M302 172l-3 5h6z
M108 67l-3 5h6z
M289 1l-3 5h6z
M306 113l-3 5h6z
M236 225l-3 5h6z
M325 47l-3 5h6z
M208 42l-3 5h6z
M305 221l-3 5h6z
M108 52l-3 5h6z
M119 43l-3 5h6z
M242 88l-3 5h6z
M189 65l-3 5h6z
M295 176l-3 5h6z
M66 1l-3 5h6z
M334 221l-3 5h6z
M244 59l-3 5h6z
M248 38l-3 5h6z
M325 139l-3 5h6z
M251 2l-3 5h6z
M282 81l-3 5h6z
M344 33l-3 5h6z
M333 64l-3 5h6z
M305 303l-3 5h6z
M231 212l-3 5h6z
M233 113l-3 5h6z
M205 110l-3 5h6z
M121 43l-3 5h6z
M71 18l-3 5h6z
M283 93l-3 5h6z
M70 1l-3 5h6z
M319 151l-3 5h6z
M342 158l-3 5h6z
M31 11l-3 5h6z
M270 202l-3 5h6z
M264 14l-3 5h6z
M216 72l-3 5h6z
M182 128l-3 5h6z
M326 51l-3 5h6z
M53 13l-3 5h6z
M290 105l-3 5h6z
M303 189l-3 5h6z
M206 11l-3 5h6z
M63 4l-3 5h6z
M212 182l-3 5h6z
M113 99l-3 5h6z
M319 42l-3 5h6z
M301 8l-3 5h6z
M256 26l-3 5h6z
M241 92l-3 5h6z
M345 187l-3 5h6z
M279 189l-3 5h6z
M105 20l-3 5h6z
M348 119l-3 5h6z
M122 60l-3 5h6z
M341 321l-3 5h6z
M349 177l-3 5h6z
M201 184l-3 5h6z
M54 29l-3 5h6z
M317 225l-3 5h6z
M93 15l-3 5h6z
M315 175l-3 5h6z
M78 58l-3 5h6z
M320 73l-3 5h6z
M252 105l-3 5h6z
M293 177l-3 5h6z
M175 2l-3 5h6z
M278 114l-3 5h6z
M234 58l-3 5h6z
M297 32l-3 5h6z
M349 277l-3 5h6z
M320 144l-3 5h6z
M320 10l-3 5h6z
M220 132l-3 5h6z
M280 139l-3 5h6z
M176 132l-3 5h6z
M77 61l-3 5h6z
M215 125l-3 5h6z
M317 132l-3 5h6z
M200 132l-3 5h6z
M326 10l-3 5h6z
M174 17l-3 5h6z
M222 90l-3 5h6z
M303 86l-3 5h6z
M69 30l-3 5h6z
M312 185l-3 5h6z
M237 43l-3 5h6z
M265 198l-3 5h6z
M312 64l-3 5h6z
M263 137l-3 5h6z
M316 162l-3 5h6z
M338 161l-3 5h6z
M326 281l-3 5h6z
M276 14l-3 5h6z
M92 16l-3 5h6z
M274 19l-3 5h6z
M217 145l-3 5h6z
M219 0l-3 5h6z
M297 95l-3 5h6z
M101 36l-3 5h6z
M237 109l-3 5h6z
M210 73l-3 5h6z
M344 294l-3 5h6z
M292 291l-3 5h6z
M234 120l-3 5h6z
M307 86l-3 5h6z
M191 12l-3 5h6z
M215 138l-3 5h6z
M277 98l-3 5h6z
M341 331l-3 5h6z
M193 106l-3 5h6z
M324 120l-3 5h6z
M237 186l-3 5h6z
M221 18l-3 5h6z
M348 99l-3 5h6z
M295 171l-3 5h6z
M338 139l-3 5h6z
M333 110l-3 5h6z
M255 157l-3 5h6z
M103 44l-3 5h6z
M183 47l-3 5h6z
M210 145l-3 5h6z
M230 191l-3 5h6z
M220 105l-3 5h6z
M131 5l-3 5h6z
M68 28l-3 5h6z
M268 56l-3 5h6z
M285 264l-3 5h6z
M150 91l-3 5h6z
M306 69l-3 5h6z"/>
<path fill="#122e28" d="M123 320l-4 8h8z
M28 156l-4 8h8z
M46 113l-4 8h8z
M209 312l-4 8h8z
M244 284l-4 8h8z
M11 172l-4 8h8z
M77 119l-4 8h8z
M254 349l-4 8h8z
M120 339l-4 8h8z
M188 247l-4 8h8z
M124 220l-4 8h8z
M75 217l-4 8h8z
M194 222l-4 8h8z
M149 173l-4 8h8z
M119 175l-4 8h8z
M61 315l-4 8h8z
M122 284l-4 8h8z
M177 252l-4 8h8z
M271 336l-4 8h8z
M22 248l-4 8h8z
M133 255l-4 8h8z
M19 184l-4 8h8z
M20 37l-4 8h8z
M108 296l-4 8h8z
M239 274l-4 8h8z
M78 322l-4 8h8z
M22 86l-4 8h8z
M89 167l-4 8h8z
M126 262l-4 8h8z
M52 270l-4 8h8z
M27 152l-4 8h8z
M50 281l-4 8h8z
M242 251l-4 8h8z
M8 187l-4 8h8z
M78 271l-4 8h8z
M81 337l-4 8h8z
M60 191l-4 8h8z
M24 136l-4 8h8z
M109 214l-4 8h8z
M305 313l-4 8h8z
M196 338l-4 8h8z
M74 189l-4 8h8z
M0 121l-4 8h8z
M293 302l-4 8h8z
M1 156l-4 8h8z
M29 195l-4 8h8z
M164 203l-4 8h8z
M149 301l-4 8h8z
M119 273l-4 8h8z
M52 194l-4 8h8z
M57 300l-4 8h8z
M73 253l-4 8h8z
M227 310l-4 8h8z
M83 211l-4 8h8z
M226 297l-4 8h8z
M29 166l-4 8h8z
M70 95l-4 8h8z
M228 261l-4 8h8z
M112 143l-4 8h8z
M184 228l-4 8h8z
M129 262l-4 8h8z
M2 278l-4 8h8z
M28 212l-4 8h8z
M112 302l-4 8h8z
M238 330l-4 8h8z
M48 87l-4 8h8z
M269 332l-4 8h8z
M85 93l-4 8h8z
M172 188l-4 8h8z
M126 342l-4 8h8z
M143 202l-4 8h8z
M77 300l-4 8h8z
M36 225l-4 8h8z
M228 308l-4 8h8z
M226 291l-4 8h8z
M257 266l-4 8h8z
M105 344l-4 8h8z
M18 189l-4 8h8z
M203 219l-4 8h8z
M124 183l-4 8h8z
M231 248l-4 8h8z
M208 307l-4 8h8z
M56 333l-4 8h8z
M21 314l-4 8h8z
M184 189l-4 8h8z
M225 263l-4 8h8z
M149 313l-4 8h8z
M225 269l-4 8h8z
M75 189l-4 8h8z
M192 349l-4 8h8z
M155 327l-4 8h8z
M216 247l-4 8h8z
M201 220l-4 8h8z
M8 40l-4 8h8z
M18 93l-4 8h8z
M187 307l-4 8h8z
M21 139l-4 8h8z
M204 340l-4 8h8z
M236 320l-4 8h8z
M187 190l-4 8h8z
M54 108l-4 8h8z
M3 270l-4 8h8z
M192 294l-4 8h8z
M124 332l-4 8h8z
M82 86l-4 8h8z
M11 309l-4 8h8z
M130 300l-4 8h8z
M21 227l-4 8h8z
M42 56l-4 8h8z
M211 274l-4 8h8z
M53 64l-4 8h8z
M37 308l-4 8h8z
M12 337l-4 8h8z
M41 303l-4 8h8z
M44 310l-4 8h8z
M4 135l-4 8h8z
M142 335l-4 8h8z
M79 142l-4 8h8z
M84 99l-4 8h8z
M97 134l-4 8h8z
M224 240l-4 8h8z
M242 318l-4 8h8z
M28 297l-4 8h8z
M122 174l-4 8h8z
M35 125l-4 8h8z
M202 286l-4 8h8z
M60 144l-4 8h8z
M34 299l-4 8h8z
M144 303l-4 8h8z
M50 118l-4 8h8z
M142 150l-4 8h8z
M48 338l-4 8h8z
M302 347l-4 8h8z
M6 222l-4 8h8z
M45 95l-4 8h8z
M15 294l-4 8h8z
M21 201l-4 8h8z
M220 263l-4 8h8z
M55 97l-4 8h8z
M119 277l-4 8h8z
M240 245l-4 8h8z
M116 181l-4 8h8z
M155 161l-4 8h8z
M39 260l-4 8h8z
M322 345l-4 8h8z
M187 309l-4 8h8z
M114 164l-4 8h8z
M250 284l-4 8h8z
M85 101l-4 8h8z
M8 287l-4 8h8z
M152 152l-4 8h8z
M162 282l-4 8h8z
M146 349l-4 8h8z
M109 289l-4 8h8z
M30 249l-4 8h8z
M129 171l-4 8h8z
M147 271l-4 8h8z
M40 153l-4 8h8z
M103 160l-4 8h8z
M68 324l-4 8h8z
M97 342l-4 8h8z
M101 343l-4 8h8z
M137 336l-4 8h8z
M14 103l-4 8h8z
M40 303l-4 8h8z
M120 332l-4 8h8z
M10 118l-4 8h8z
M102 188l-4 8h8z
M220 338l-4 8h8z
M242 275l-4 8h8z
M23 147l-4 8h8z
M59 307l-4 8h8z
M137 334l-4 8h8z
M253 324l-4 8h8z
M188 322l-4 8h8z
M23 45l-4 8h8z
M15 291l-4 8h8z
M33 231l-4 8h8z
M55 215l-4 8h8z
M56 59l-4 8h8z
M29 77l-4 8h8z
M1 54l-4 8h8z
M118 320l-4 8h8z
M226 341l-4 8h8z
M155 246l-4 8h8z
M102 127l-4 8h8z
M23 28l-4 8h8z
M20 346l-4 8h8z
M61 156l-4 8h8z
M245 347l-4 8h8z
M88 179l-4 8h8z
M88 234l-4 8h8z
M151 260l-4 8h8z
M303 307l-4 8h8z
M151 256l-4 8h8z
M26 96l-4 8h8z
M50 198l-4 8h8z
M54 79l-4 8h8z
M204 251l-4 8h8z
M272 346l-4 8h8z
M42 140l-4 8h8z
M68 116l-4 8h8z
M181 202l-4 8h8z
M153 250l-4 8h8z
M194 318l-4 8h8z
M11 86l-4 8h8z
M94 131l-4 8h8z
M24 107l-4 8h8z
M15 265l-4 8h8z
M102 180l-4 8h8z
M261 287l-4 8h8z
M12 109l-4 8h8z
M0 30l-4 8h8z
M28 182l-4 8h8z
M158 263l-4 8h8z
M66 164l-4 8h8z
M84 307l-4 8h8z
M174 294l-4 8h8z
M19 194l-4 8h8z
M117 333l-4 8h8z
M5 205l-4 8h8z
M132 175l-4 8h8z
M40 245l-4 8h8z
M73 176l-4 8h8z
M168 304l-4 8h8z
M1 25l-4 8h8z
M269 275l-4 8h8z
M19 128l-4 8h8z
M191 345l-4 8h8z
M36 246l-4 8h8z
M207 214l-4 8h8z
M113 321l-4 8h8z
M306 322l-4 8h8z
M102 302l-4 8h8z
M64 187l-4 8h8z
M141 267l-4 8h8z
M109 253l-4 8h8z
M227 339l-4 8h8z
M142 194l-4 8h8z"/>
<path fill="#447454" d="M123 320l-3 5h6z
M28 156l-3 5h6z
M46 113l-3 5h6z
M209 312l-3 5h6z
M244 284l-3 5h6z
M11 172l-3 5h6z
M77 119l-3 5h6z
M254 349l-3 5h6z
M120 339l-3 5h6z
M188 247l-3 5h6z
M124 220l-3 5h6z
M75 217l-3 5h6z
M194 222l-3 5h6z
M149 173l-3 5h6z
M119 175l-3 5h6z
M61 315l-3 5h6z
M122 284l-3 5h6z
M177 252l-3 5h6z
M271 336l-3 5h6z
M22 248l-3 5h6z
M133 255l-3 5h6z
M19 184l-3 5h6z
M20 37l-3 5h6z
M108 296l-3 5h6z
M239 274l-3 5h6z
M78 322l-3 5h6z
M22 86l-3 5h6z
M89 167l-3 5h6z
M126 262l-3 5h6z
M52 270l-3 5h6z
M27 152l-3 5h6z
M50 281l-3 5h6z
M242 251l-3 5h6z
M8 187l-3 5h6z
M78 271l-3 5h6z
M81 337l-3 5h6z
M60 191l-3 5h6z
M24 136l-3 5h6z
M109 214l-3 5h6z
M305 313l-3 5h6z
M196 338l-3 5h6z
M74 189l-3 5h6z
M0 121l-3 5h6z
M293 302l-3 5h6z
M1 156l-3 5h6z
M29 195l-3 5h6z
M164 203l-3 5h6z
M149 301l-3 5h6z
M119 273l-3 5h6z
M52 194l-3 5h6z
M57 300l-3 5h6z
M73 253l-3 5h6z
M227 310l-3 5h6z
M83 211l-3 5h6z
M226 297l-3 5h6z
M29 166l-3 5h6z
M70 95l-3 5h6z
M228 261l-3 5h6z
M112 143l-3 5h6z
M184 228l-3 5h6z
M129 262l-3 5h6z
M2 278l-3 5h6z
M28 212l-3 5h6z
M112 302l-3 5h6z
M238 330l-3 5h6z
M48 87l-3 5h6z
M269 332l-3 5h6z
M85 93l-3 5h6z
M172 188l-3 5h6z
M126 342l-3 5h6z
M143 202l-3 5h6z
M77 300l-3 5h6z
M36 225l-3 5h6z
M228 308l-3 5h6z
M226 291l-3 5h6z
M257 266l-3 5h6z
M105 344l-3 5h6z
M18 189l-3 5h6z
M203 219l-3 5h6z
M124 183l-3 5h6z
M231 248l-3 5h6z
M208 307l-3 5h6z
M56 333l-3 5h6z
M21 314l-3 5h6z
M184 189l-3 5h6z
M225 263l-3 5h6z
M149 313l-3 5h6z
M225 269l-3 5h6z
M75 189l-3 5h6z
M192 349l-3 5h6z
M155 327l-3 5h6z
M216 247l-3 5h6z
M201 220l-3 5h6z
M8 40l-3 5h6z
M18 93l-3 5h6z
M187 307l-3 5h6z
M21 139l-3 5h6z
M204 340l-3 5h6z
M236 320l-3 5h6z
M187 190l-3 5h6z
M54 108l-3 5h6z
M3 270l-3 5h6z
M192 294l-3 5h6z
M124 332l-3 5h6z
M82 86l-3 5h6z
M11 309l-3 5h6z
M130 300l-3 5h6z
M21 227l-3 5h6z
M42 56l-3 5h6z
M211 274l-3 5h6z
M53 64l-3 5h6z
M37 308l-3 5h6z
M12 337l-3 5h6z
M41 303l-3 5h6z
M44 310l-3 5h6z
M4 135l-3 5h6z
M142 335l-3 5h6z
M79 142l-3 5h6z
M84 99l-3 5h6z
M97 134l-3 5h6z
M224 240l-3 5h6z
M242 318l-3 5h6z
M28 297l-3 5h6z
M122 174l-3 5h6z
M35 125l-3 5h6z
M202 286l-3 5h6z
M60 144l-3 5h6z
M34 299l-3 5h6z
M144 303l-3 5h6z
M50 118l-3 5h6z
M142 150l-3 5h6z
M48 338l-3 5h6z
M302 347l-3 5h6z
M6 222l-3 5h6z
M45 95l-3 5h6z
M15 294l-3 5h6z
M21 201l-3 5h6z
M220 263l-3 5h6z
M55 97l-3 5h6z
M119 277l-3 5h6z
M240 245l-3 5h6z
M116 181l-3 5h6z
M155 161l-3 5h6z
M39 260l-3 5h6z
M322 345l-3 5h6z
M187 309l-3 5h6z
M114 164l-3 5h6z
M250 284l-3 5h6z
M85 101l-3 5h6z
M8 287l-3 5h6z
M152 152l-3 5h6z
M162 282l-3 5h6z
M146 349l-3 5h6z
M109 289l-3 5h6z
M30 249l-3 5h6z
M129 171l-3 5h6z
M147 271l-3 5h6z
M40 153l-3 5h6z
M103 160l-3 5h6z
M68 324l-3 5h6z
M97 342l-3 5h6z
M101 343l-3 5h6z
M137 336l-3 5h6z
M14 103l-3 5h6z
M40 303l-3 5h6z
M120 332l-3 5h6z
M10 118l-3 5h6z
M102 188l-3 5h6z
M220 338l-3 5h6z
M242 275l-3 5h6z
M23 147l-3 5h6z
M59 307l-3 5h6z
M137 334l-3 5h6z
M253 324l-3 5h6z
M188 322l-3 5h6z
M23 45l-3 5h6z
M15 291l-3 5h6z
M33 231l-3 5h6z
M55 215l-3 5h6z
M56 59l-3 5h6z
M29 77l-3 5h6z
M1 54l-3 5h6z
M118 320l-3 5h6z
M226 341l-3 5h6z
M155 246l-3 5h6z
M102 127l-3 5h6z
M23 28l-3 5h6z
M20 346l-3 5h6z
M61 156l-3 5h6z
M245 347l-3 5h6z
M88 179l-3 5h6z
M88 234l-3 5h6z
M151 260l-3 5h6z
M303 307l-3 5h6z
M151 256l-3 5h6z
M26 96l-3 5h6z
M50 198l-3 5h6z
M54 79l-3 5h6z
M204 251l-3 5h6z
M272 346l-3 5h6z
M42 140l-3 5h6z
M68 116l-3 5h6z
M181 202l-3 5h6z
M153 250l-3 5h6z
M194 318l-3 5h6z
M11 86l-3 5h6z
M94 131l-3 5h6z
M24 107l-3 5h6z
M15 265l-3 5h6z
M102 180l-3 5h6z
M261 287l-3 5h6z
M12 109l-3 5h6z
M0 30l-3 5h6z
M28 182l-3 5h6z
M158 263l-3 5h6z
M66 164l-3 5h6z
M84 307l-3 5h6z
M174 294l-3 5h6z
M19 194l-3 5h6z
M117 333l-3 5h6z
M5 205l-3 5h6z
M132 175l-3 5h6z
M40 245l-3 5h6z
M73 176l-3 5h6z
M168 304l-3 5h6z
M1 25l-3 5h6z
M269 275l-3 5h6z
M19 128l-3 5h6z
M191 345l-3 5h6z
M36 246l-3 5h6z
M207 214l-3 5h6z
M113 321l-3 5h6z
M306 322l-3 5h6z
M102 302l-3 5h6z
M64 187l-3 5h6z
M141 267l-3 5h6z
M109 253l-3 5h6z
M227 339l-3 5h6z
M142 194l-3 5h6z"/>
<path d="M-8 -4L37 40 77 63 108 108 141 130 154 161 201 189 222 224 254 246 276 287 323 314 363 360" fill="none" stroke="#19242c" stroke-width="27" stroke-linejoin="round"/>
<path d="M-8 -4L37 40 77 63 108 108 141 130 154 161 201 189 222 224 254 246 276 287 323 314 363 360" fill="none" stroke="#476361" stroke-width="21" stroke-linejoin="round"/>
<path d="M-8 -4L37 40 77 63 108 108 141 130 154 161 201 189 222 224 254 246 276 287 323 314 363 360" fill="none" stroke="#18526a" stroke-width="17" stroke-linejoin="round"/>
<path d="M-8 -4L37 40 77 63 108 108 141 130 154 161 201 189 222 224 254 246 276 287 323 314 363 360" fill="none" stroke="#26768b" stroke-width="10" stroke-linejoin="round"/>
<path d="M-8 -4L37 40 77 63 108 108 141 130 154 161 201 189 222 224 254 246 276 287 323 314 363 360" fill="none" stroke="#4196a3" stroke-width="2" stroke-linejoin="round"/>
<path d="M46 305L42 245 48 195 39 139 42 73 66 47 127 43 187 49 243 43 306 46 310 116 304 174 313 224 309 281 283 305 219 310 165 302 109 309 46 305 99 255 142 216 181 173 224 135 261 88 306 46" fill="none" stroke="#202025" stroke-width="11" stroke-linejoin="round"/>
<path d="M46 305L42 245 48 195 39 139 42 73 66 47 127 43 187 49 243 43 306 46 310 116 304 174 313 224 309 281 283 305 219 310 165 302 109 309 46 305 99 255 142 216 181 173 224 135 261 88 306 46" fill="none" stroke="#796756" stroke-width="7" stroke-linejoin="round"/>
<path d="M46 305L42 245 48 195 39 139 42 73 66 47 127 43 187 49 243 43 306 46 310 116 304 174 313 224 309 281 283 305 219 310 165 302 109 309 46 305 99 255 142 216 181 173 224 135 261 88 306 46" fill="none" stroke="#ad956e" stroke-width="2" stroke-linejoin="round"/>
<rect x="39" y="232" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="39" y="151" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="37" y="88" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="102" y="42" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<rect x="163" y="44" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<rect x="224" y="42" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<rect x="305" y="112" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<rect x="305" y="181" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<rect x="308" y="249" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<rect x="246" y="305" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="180" y="301" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="122" y="304" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="86" y="262" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="116" y="234" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="145" y="207" width="6" height="6" fill="#92e1b5" stroke="#191d25"/>
<rect x="207" y="144" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<rect x="237" y="112" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<rect x="264" y="79" width="6" height="6" fill="#ff927a" stroke="#191d25"/>
<g transform="translate(45 306)">
<path d="M0 -29L26 -13 26 13 0 29 -26 13 -26 -13Z" fill="#1d262b" stroke="#85e9bd" stroke-width="2"/>
<path d="M-14 10V-6L-7 0 0 -18 7 0 14 -6V10Z" fill="#85e9bd"/>
<path d="M0 -6L4 3 0 9 -4 3Z" fill="#19252c"/>
</g>
<g transform="translate(306 46)">
<path d="M0 -29L26 -13 26 13 0 29 -26 13 -26 -13Z" fill="#1d262b" stroke="#ff796a" stroke-width="2"/>
<path d="M-14 10V-6L-7 0 0 -18 7 0 14 -6V10Z" fill="#ff796a"/>
<path d="M0 -6L4 3 0 9 -4 3Z" fill="#19252c"/>
</g>
</svg>]=],Vec2(704,704),"chen_terrain_v1")
	badges = {
		Render.LoadSvgString([=[<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="M12 1L22 7V18L12 23 2 18V7Z" fill="#101c24" stroke="#abb3bc" stroke-width="1.5"/><path d="M5 17L11 7 9 5H11L12 6 13 5H15L13 7 19 17H14L12 12 10 17Z" fill="#abb3bc"/></svg>]=],Vec2(60,60),"chen_badge_0_v1"),
		Render.LoadSvgString([=[<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="M12 1L22 7V18L12 23 2 18V7Z" fill="#101c24" stroke="#64ffc3" stroke-width="1.5"/><path d="M5 17L11 7 9 5H11L12 6 13 5H15L13 7 19 17H14L12 12 10 17Z" fill="#64ffc3"/></svg>]=],Vec2(60,60),"chen_badge_1_v1"),
		Render.LoadSvgString([=[<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="M12 1L22 7V18L12 23 2 18V7Z" fill="#101c24" stroke="#ffce57" stroke-width="1.5"/><path d="M5 17L11 7 9 5H11L12 6 13 5H15L13 7 19 17H14L12 12 10 17Z" fill="#ffce57"/></svg>]=],Vec2(60,60),"chen_badge_2_v1"),
		Render.LoadSvgString([=[<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="M12 1L22 7V18L12 23 2 18V7Z" fill="#101c24" stroke="#ffffff" stroke-width="1.5"/><path d="M5 17L11 7 9 5H11L12 6 13 5H15L13 7 19 17H14L12 12 10 17Z" fill="#ffffff"/></svg>]=],Vec2(60,60),"chen_badge_3_v1"),
	}
end

local page_index = 0
local ink = Color(14,22,30,255)
local paper = Color(237,244,246,255)
local muted = Color(157,179,194,255)
local jade = Color(102,229,190,255)
local slate = Color(32,46,60,255)
local function box(x,y,w,h,tint,r)
	Render.FilledRect(Vec2(x,y),Vec2(x+w,y+h),tint,r or 6)
end
local function center_text(x,y,w,label,size,tint)
	Render.Text(font,size,label,Vec2(x+(w-Render.TextSize(font,size,label).x)/2,y),tint)
end
local function roster(click,left,top)
	local x = left+370
	local pages = math.max(1,math.ceil(#marks/5))
	page_index = math.min(page_index,pages-1)
	if pages>1 and click and Input.IsCursorInRect(x,top+354,268,28) then
		page_index = (page_index+1)%pages
	end
	if #marks==0 then
		box(x,top,268,74,slate)
		center_text(x,top+26,268,L("ca_empty"),14,muted)
	end
	for row=0,4 do
		local m = marks[page_index*5+row+1]
		if not m then break end
		local y = top+row*71
		box(x,y,268,65,Color(25,38,51,255),8)
		Render.FilledCircle(Vec2(x+17,y+15),10,m.color)
		center_text(x+7,y+7,20,tostring(m.slot),12,ink)
		Render.Text(font,Render.TextSize(font,13,m.name).x>128 and 11 or 13,m.name,Vec2(x+34,y+6),paper)
		local life = m.hp<28 and Color(255,122,109,255) or m.hp<55 and colors.S or jade
		center_text(x+164,y+6,47,m.hp.."%",12,life)
		box(x+214,y+5,46,19,ink,5)
		center_text(x+213,y+6,49,m.status=="COMBO" and "GO" or m.status,12,m.color)
		box(x+9,y+29,250,3,slate,1)
		box(x+9,y+29,math.max(1,2.5*m.hp),3,life,1)
		for j=0,3 do
			local bx = x+8+j*64
			local over = Input.IsCursorInRect(bx,y+37,60,23)
			if click and over and (m.lane or 0)~=j then
				m.lane = j>0 and j or nil
				m.step,m.goal = nil,nil
				routes[m.id],orders[m.id] = nil,nil
			end
			local chosen = (m.lane or 0)==j
			box(bx,y+37,60,23,chosen and m.color or over and Color(62,82,102,255) or slate,5)
			center_text(bx,y+40,60,lane_names[j] or L("ca_jungle"),12,chosen and ink or paper)
		end
	end
	if pages>1 then
		box(x,top+356,268,26,slate)
		center_text(x,top+361,268,(page_index+1).." / "..pages.."   >>",13,paper)
	else
		center_text(x,top+361,268,L("ca_legend"),12,muted)
	end
end

local preset_keys = {"ca_light","ca_dark","ca_all","ca_none"}
local function presets(click,left,top)
	for i,key in ipairs(preset_keys) do
		local x,y = left+(i-1)*69,top+356
		local hover = Input.IsCursorInRect(x,y,65,26)
		local matches = #camps>0
		for _,c in ipairs(camps) do
			local allow = i==3 or c.side==i
			if click and hover then
				blocked[c.id] = not allow
				visited[c.id] = nil
			end
			if allow == (blocked[c.id] == true) then matches=false end
		end
		local tint = i==1 and colors.A or i==2 and Color(255,136,127,255) or colors.B
		Render.FilledRect(Vec2(x,y),Vec2(x+65,y+26),matches and tint or hover and Color(60,77,92,255) or Color(34,46,60,255),5)
		local label = L(key)
		Render.Text(font,12,label,Vec2(x+32-Render.TextSize(font,12,label).x/2,y+5),matches and Color(14,21,30,255) or tint)
	end
end
local function camp_map(click,x,y)
	local left,top = px+16,py+80
	local white = Color(232,241,247,255)
	local dim = Color(97,108,124,255)
	Render.FilledRect(Vec2(left,top),Vec2(left+352,top+352),Color(23,39,45,255),6)
	load_map()
	if terrain and terrain ~= 0 then Render.Image(terrain,Vec2(left,top),Vec2(352,352),Color(255,255,255,255),6) end
	local function dot(p)
		return left+176+p.x*scale,top+176-p.y*scale
	end
	roster(click,left,top)
	for _,m in ipairs(marks) do
		if m.goal and farm then
			local ax,ay = dot(m.point)
			local bx,by = dot(m.goal)
			Render.Line(Vec2(ax,ay),Vec2(bx,by),Color(9,16,24,215),4)
			Render.Line(Vec2(ax,ay),Vec2(bx,by),m.color,2)
			Render.Circle(Vec2(bx,by),12,m.color,2)
		end
	end
	local selected,limit = nil,13
	for _,c in ipairs(camps) do
		local dx,dy = dot(c.center)
		local d = math.sqrt((dx-x)^2+(dy-y)^2)
		if d<limit then selected,limit = c,d end
	end
	if click then
		if selected then
			blocked[selected.id] = not blocked[selected.id]
			visited[selected.id] = nil
		end
	end
	presets(click,left,top)
	local hx,hy = dot(pos(Heroes.GetLocal()))
	local total = 0
	local hover_id
	for i,c in ipairs(camps) do
		local dx,dy = dot(c.center)
		local color = blocked[c.id] and dim or farm and c.owner and colors.S or colors.A
		if not blocked[c.id] then total = total+1 end
		local badge = badges[c == selected and 4 or blocked[c.id] and 1 or farm and c.owner and 3 or 2]
		local size = c == selected and 26 or 22
		if badge and badge ~= 0 then
			Render.ImageCentered(badge,Vec2(dx,dy),Vec2(size,size),Color(255,255,255,255))
		else
			Render.FilledCircle(Vec2(dx,dy),9,color)
		end
		if c == selected then hover_id = i end
		local label = tostring(i)
		local p,visible = Render.WorldToScreen(c.center)
		if visible then Render.Text(font,16,"#"..label,Vec2(p.x,p.y),color) end
	end
	Render.FilledCircle(Vec2(hx,hy),6,white)
	Render.FilledCircle(Vec2(hx,hy),4,Color(42,142,255,255))
	local drawn = {}
	for _,m in ipairs(marks) do
		local ax,ay = dot(m.point)
		local bx,by = ax,ay
		for i=1,16 do
			local free = true
			for _,p in ipairs(drawn) do
				if (p.x-bx)^2+(p.y-by)^2<289 then free=false break end
			end
			if free then break end
			bx = ax+math.cos(i*2.4)*math.sqrt(i)*18
			by = ay+math.sin(i*2.4)*math.sqrt(i)*18
		end
		bx,by = math.max(left+9,math.min(left+343,bx)),math.max(top+9,math.min(top+343,by))
		drawn[#drawn+1] = Vec2(bx,by)
		Render.Line(Vec2(ax,ay),Vec2(bx,by),m.color,1)
		Render.FilledCircle(Vec2(bx,by),9,Color(10,17,25,255))
		Render.FilledCircle(Vec2(bx,by),8,m.color)
		local n = tostring(m.slot)
		Render.Text(font,11,n,Vec2(bx-Render.TextSize(font,11,n).x/2,by-7),Color(10,17,25,255))
	end
	if hover_id then
		local tx,ty = dot(selected.center)
		tx = math.max(left+18,math.min(left+334,tx))
		ty = ty < top+36 and ty+24 or ty-24
		local label = "#"..hover_id
		Render.FilledRect(Vec2(tx-17,ty-10),Vec2(tx+17,ty+10),Color(10,18,24,248),5)
		Render.Text(font,12,label,Vec2(tx-Render.TextSize(font,12,label).x/2,ty-7),white)
	end
	Render.Text(font,13,total.." / "..#camps,Vec2(left+282,top+362),white)
end

local function panel()
	local screen = Render.ScreenSize()
	if reset_panel or not py then
		px = math.max(0,screen.x-(expanded and 670 or 272)-24)
		py = math.floor(screen.y*0.18)
		reset_panel = false
	end
	local x,y = Input.GetCursorPos()
	local down = Input.IsKeyDown(Enum.ButtonCode.KEY_MOUSE1)
	local width = expanded and 670 or 272
	local click = down and not pressed and not Input.IsInputCaptured()
	if not down or Input.IsInputCaptured() then
		drag = nil
	elseif click then
		if Input.IsCursorInRect(px+width-111,py+8,100,30) then
			farm = not farm
			stop = not farm
			next_tick=0
			click=false
		elseif Input.IsCursorInRect(px+10,py+46,width-20,29) then
			expanded = not expanded
			click = false
		elseif Input.IsCursorInRect(px,py,width,44) then
			drag = {x=x-px,y=y-py}
		end
	end
	pressed = down
	if drag then px,py = x-drag.x,y-drag.y end
	width = expanded and 670 or 272
	local height = expanded and 478 or 84
	px = math.max(0,math.min(px,screen.x-width))
	py = math.max(0,math.min(py,screen.y-height))
	local paused = farm and (in_combo or GameRules.IsPaused())
	local tint = paused and colors.S or farm and jade or muted
	local status = paused and L("ca_pause") or farm and L("ca_yes") or L("ca_no")
	box(px-3,py-2,width+6,height+7,Color(0,0,0,95),15)
	box(px,py,width,height,ink,12)
	local crest = {{14,16},{19,21},{23,13},{27,21},{32,16},{29,28},{17,28},{14,16}}
	for i=2,#crest do
		local a,b = crest[i-1],crest[i]
		Render.Line(Vec2(px+a[1],py+a[2]),Vec2(px+b[1],py+b[2]),Color(243,202,119,255),2)
	end
	Render.Text(font,15,"ЧЕН ХАУС",Vec2(px+40,py+11),paper)
	box(px+122,py+11,31,24,slate,7)
	center_text(px+122,py+14,31,tostring(count),13,jade)
	local sx=px+width-111
	box(sx,py+8,100,30,slate,15)
	center_text(sx,py+14,59,paused and status or L("ca_farm"),13,tint)
	box(sx+58,py+15,33,16,farm and tint or Color(78,98,114,255),8)
	Render.FilledCircle(Vec2(sx+(farm and 83 or 66),py+23),6,farm and ink or paper)
	if expanded then
		local forest,pushing,healing = 0,0,0
		for _,m in ipairs(marks) do
			if m.status=="HP" then healing=healing+1 elseif m.lane then pushing=pushing+1 else forest=forest+1 end
		end
		local ru = L("ca_lang")=="ru"
		local summary = (ru and "Лес  " or "Farm  ")..forest..(ru and "      Линии  " or "      Lanes  ")..pushing..(ru and "      Лечение  " or "      Healing  ")..healing
		center_text(px+164,py+14,305,summary,13,muted)
		Render.FilledCircle(Vec2(sx-72,py+23),3,tint)
		center_text(sx-66,py+14,60,in_combo and (ru and "КОМБО" or "COMBO") or status,12,tint)
		Render.Line(Vec2(px+16,py+45),Vec2(px+654,py+45),slate,1)
		Render.Text(font,13,L("ca_map"),Vec2(px+16,py+55),muted)
		Render.Text(font,13,L("ca_units"),Vec2(px+386,py+55),muted)
		box(px+552,py+50,102,24,slate,6)
		center_text(px+552,py+54,102,L("ca_close"),12,jade)
		camp_map(click,x,y)
	else
		box(px+10,py+46,252,28,slate,7)
		Render.Text(font,13,L("ca_jobs"),Vec2(px+21,py+51),paper)
		Render.Text(font,15,"+",Vec2(px+239,py+50),jade)
	end
end

function script.OnDraw()
	local hero = Heroes.GetLocal()
	if not enabled:Get() or not hero or NPC.GetUnitName(hero) ~= "npc_dota_hero_chen" then return end
	font = font or Render.LoadFont("Segoe UI",0,600)
	panel()
	if not tags:Get() or #labels == 0 then return end
	local used = {}
	for _,item in ipairs(labels) do
		local p,visible = Render.WorldToScreen(item[1])
		if visible and (p.x<px-50 or p.x>px+(expanded and 720 or 290) or p.y<py or p.y>py+(expanded and 498 or 104)) then
			local x,y = p.x-Render.TextSize(font,12,item[2]).x/2,p.y-14
			for i=1,4 do
				local overlap = false
				for _,point in ipairs(used) do
					if math.abs(point.x-x)<100 and math.abs(point.y-y)<14 then overlap = true break end
				end
				if not overlap then break end
				y = y-14
			end
			used[#used+1] = Vec2(x,y)
			Render.Text(font,12,item[2],Vec2(x+1,y+1),Color(0,0,0,255))
			Render.Text(font,12,item[2],Vec2(x,y),colors[item[3]])
		end
	end
end

return script
