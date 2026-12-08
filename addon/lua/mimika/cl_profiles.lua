-- Профиль для модели: готовый (profiles/*.lua) или угаданный по именам морфов,
-- поверх него то, что сохранено из меню в data/mimika/profiles/*.json
local cache = {}

local function userPath( model )
	return "mimika/profiles/" .. string.gsub( string.StripExtension( string.lower( model ) ), "[^%w]+", "_" ) .. ".json"
end

function MIMIKA.LoadUser( model )
	local raw = file.Read( userPath( model ), "DATA" )
	local t = raw and util.JSONToTable( raw ) or {}
	t.emotions, t.mouth, t.blink, t.brows = t.emotions or {}, t.mouth or {}, t.blink or {}, t.brows or {}
	return t
end

function MIMIKA.SaveUser( model, t )
	file.CreateDir( "mimika/profiles" )
	file.Write( userPath( model ), util.TableToJSON( t, true ) )
	cache = {}
	MIMIKA.Generation = ( MIMIKA.Generation or 0 ) + 1
end

-- Первое имя из списка, которое есть у модели
local function pick( has, names, weight, out )
	for _, n in ipairs( names ) do
		if has[ n ] then
			out[ has[ n ] ] = weight or 1
			return true
		end
	end
end

local function set( has, spec )
	local out = {}
	for _, s in ipairs( spec ) do pick( has, s[ 1 ], s[ 2 ], out ) end
	return next( out ) and out or nil
end

local function both( name, weight )
	return { { { "left_" .. name }, weight }, { { "right_" .. name }, weight } }
end

local function join( ... )
	local out = {}
	for _, t in ipairs( { ... } ) do table.Add( out, t ) end
	return out
end

-- Стандартные морфы HL2 и имена из аниме/VRM-моделей
local function guess( ent )
	local has = {}
	for i = 0, ent:GetFlexNum() - 1 do
		local name = ent:GetFlexName( i )
		has[ string.lower( name ) ] = name
	end

	local jaw = { { { "jaw_drop" }, 1 } }
	local p = { name = "Авто", mouth = {}, blink = {}, brows = {}, emotions = {} }

	p.mouth.A = set( has, { { { "a", "あ", "vrc.v_aa", "mth_a", "aa", "jawopen", "mouth_a" }, 1 } } )
		or set( has, join( jaw, both( "part", 0.6 ), both( "mouth_drop", 1 ) ) )
	p.mouth.O = set( has, { { { "o", "お", "vrc.v_oh", "mth_o", "oh", "mouthfunnel", "mouth_o" }, 1 } } )
		or set( has, join( { { { "jaw_drop" }, 0.6 } }, both( "funneler", 1 ) ) )
	p.mouth.U = set( has, { { { "u", "う", "vrc.v_ou", "mth_u", "ou", "mouthpucker", "mouth_u" }, 1 } } )
		or set( has, join( { { { "jaw_drop" }, 0.25 } }, both( "puckerer", 1 ) ) )
	p.mouth.I = set( has, { { { "i", "い", "vrc.v_ih", "mth_i", "ih", "mouthstretchleft", "mouth_i" }, 1 } } )
		or set( has, join( { { { "jaw_drop" }, 0.25 } }, both( "part", 1 ), both( "stretcher", 0.6 ) ) )
	p.mouth.E = set( has, { { { "e", "え", "vrc.v_e", "mth_e", "ee", "mouth_e" }, 1 } } )
		or set( has, join( { { { "jaw_drop" }, 0.7 } }, both( "stretcher", 0.6 ), both( "mouth_drop", 0.6 ) ) )

	p.blink.L = set( has, { { { "left_lid_closer", "eyeblinkleft", "eye_blink_l", "blink_l", "ウィンク", "blink", "まばたき" }, 1 } } )
	p.blink.R = set( has, { { { "right_lid_closer", "eyeblinkright", "eye_blink_r", "blink_r", "ウィンク右", "blink", "まばたき" }, 1 } } )
	p.brows.up = set( has, join( both( "inner_raiser", 0.7 ), both( "outer_raiser", 0.7 ), { { { "browinnerup", "上" }, 1 } } ) )

	local function emotion( name, flex )
		if flex then p.emotions[ #p.emotions + 1 ] = { name = name, flex = flex } end
	end
	emotion( "Улыбка", set( has, join( both( "corner_puller", 1 ), { { { "smile", "笑い", "fun", "joy" }, 1 } } ) ) )
	emotion( "Злость", set( has, join( both( "lowerer", 1 ), { { { "angry", "怒り" }, 1 } } ) ) )
	emotion( "Грусть", set( has, join( both( "corner_depressor", 1 ), { { { "sorrow", "sad", "困る" }, 1 } } ) ) )
	emotion( "Удивление", set( has, join( both( "inner_raiser", 1 ), both( "outer_raiser", 1 ), { { { "surprised", "びっくり" }, 1 } } ) ) )
	return p
end

function MIMIKA.GetProfile( ent )
	local model = string.lower( ent:GetModel() or "" )
	if cache[ model ] then return cache[ model ] end

	local base = MIMIKA.Profiles[ model ]
	if not base then
		if ent:GetFlexNum() == 0 then return nil end
		base = guess( ent )
		base.key = model
	end

	local user = MIMIKA.LoadUser( model )
	local p = table.Copy( base )
	for _, part in ipairs( { "mouth", "blink", "brows" } ) do
		p[ part ] = p[ part ] or {}
		for k, v in pairs( user[ part ] ) do p[ part ][ k ] = v end
	end
	-- свои эмоции: для Ржумена добавляются после 35 родных, для остальных заменяют угаданные
	if #user.emotions > 0 then
		if base.bodygroup then
			for _, e in ipairs( user.emotions ) do p.emotions[ #p.emotions + 1 ] = table.Copy( e ) end
		else
			p.emotions = user.emotions
		end
	end

	cache[ model ] = p
	return p
end

-- Номер текущей эмоции. У Ржумена это bodygroup, чтобы работал и выбор из меню моделей.
function MIMIKA.EmoteOf( ent, profile )
	local nw = ent.GetNW2Int and ent:GetNW2Int( "MimikaEmo", 0 ) or 0
	if profile.bodygroup then
		local id = ent:FindBodygroupByName( profile.bodygroup )
		if id >= 0 then
			if nw >= ent:GetBodygroupCount( id ) then return nw end
			return ent:GetBodygroup( id )
		end
	end
	return nw
end
