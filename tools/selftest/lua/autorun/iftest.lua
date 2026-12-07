-- Временный аддон автотеста (ставит и убирает tools/selftest.sh)
local MODEL = "models/player/ganimator/emotiguy_requiem_seatfix.mdl"

if SERVER then
	AddCSLuaFile()
	hook.Add( "PlayerSpawn", "iftest", function( ply )
		timer.Simple( 1, function()
			ply:SetModel( MODEL )
			ply:SetSkin( 0 )
			-- другие аддоны возвращают сохранённые детали (очки), поэтому держим их снятыми
			timer.Create( "iftest_plain", 0.3, 0, function()
				for _, g in ipairs( ply:GetBodyGroups() ) do
					if g.name ~= "Emotion" and g.name ~= "Hands Pose" and ply:GetBodygroup( g.id ) ~= 0 then ply:SetBodygroup( g.id, 0 ) end
				end
			end )
			ply:StripWeapons()
			ply:Freeze( true )
			ply:SetEyeAngles( Angle( 0, 0, 0 ) )
		end )
	end )
	return
end

local function log( ... ) print( "[IFTEST] " .. string.format( ... ) ) end

local rt, steps, index, started, ready = nil, {}, 1, nil, false
local SIZE = 400

local function step( name, seconds, setup, done )
	steps[ #steps + 1 ] = { name = name, seconds = seconds, setup = setup, done = done }
end

-- кадр рендерится с другой камеры, и размытие в движении мажет его в кашу
hook.Add( "GetMotionBlurValues", "iftest", function() return 0, 0, 0, 0 end )

-- на неподвижных кадрах голос выключен
local muted = true
local function install()
	local voiceOf = MIMIKA.VoiceOf
	MIMIKA.VoiceOf = function( ent ) if not muted then return voiceOf( ent ) end end
end

-- что реально приходит из mic.py за всё время теста
local heard, quiet, loudest = {}, 0, 0
hook.Add( "Think", "iftest_voice", function()
	local v = MIMIKA.Voice
	if not v.alive then return end
	if v.loud == 0 then quiet = quiet + 1 return end
	loudest = math.max( loudest, v.loud )
	for _, k in ipairs( { "A", "O", "U", "I", "E", "S" } ) do
		if v[ k ] > 0.6 then heard[ k ] = ( heard[ k ] or 0 ) + 1 end
	end
end )

local function reset()
	muted = true
	MIMIKA.Override, MIMIKA.TestGaze = nil, { 0, 0 }
	RunConsoleCommand( "mimika_emote", "0" )
end

local function still( name, override, gaze, emote )
	step( name, 0.9, function()
		reset()
		MIMIKA.Override, MIMIKA.TestGaze = override, gaze or { 0, 0 }
		if emote then RunConsoleCommand( "mimika_emote", tostring( emote ) ) end
	end )
end

still( "neutral" )
still( "gaze_left", nil, { 26, 0 } )
still( "gaze_right", nil, { -26, 0 } )
still( "gaze_up", nil, { 0, 17 } )
still( "gaze_down", nil, { 0, -17 } )
still( "blink_100", { BlinkL = 1, BlinkR = 1 } )
still( "blink_118", { BlinkL = 1.18, BlinkR = 1.18 } )
still( "brows_none", {} )
still( "brows_up", { BrowsUpDownL = -0.7, BrowsUpDownR = -0.7 } )
for _, n in ipairs( { 1, 3, 8, 18, 21 } ) do still( "emote_" .. n, nil, nil, n ) end

-- голос из mic.py --play: должен меняться и доходить до морфов
for i = 1, 8 do
	step( "voice_" .. i, 0.83, function() reset() muted = false end, function()
		local v, st = MIMIKA.Voice, LocalPlayer().MimikaState
		local best, w = "-", 0
		for _, k in ipairs( { "A", "O", "U", "I", "E", "S" } ) do
			if v[ k ] > w then best, w = k, v[ k ] end
		end
		local open = {}
		for name, value in pairs( st.cur ) do
			if value > 0.2 then open[ #open + 1 ] = name .. "=" .. math.Round( value, 2 ) end
		end
		log( "voice alive=%s loud=%.2f %s  %s", tostring( v.alive ), v.loud, best, table.concat( open, " " ) )
	end )
end

-- свободный взгляд и моргание без подсказок
local blinks, yaws = 0, {}
step( "auto", 8, function() reset() muted = false MIMIKA.TestGaze = nil blinks, yaws = 0, {} end, function()
	local h = {}
	for k, n in pairs( heard ) do h[ #h + 1 ] = k .. ":" .. n end
	log( "heard %s quiet=%d loudest=%.2f", table.concat( h, " " ), quiet, loudest )
	log( "auto: blinks=%d yaw from %.1f to %.1f", blinks, math.min( unpack( yaws ) ), math.max( unpack( yaws ) ) )
end )

local close = false
local function draw()
	local ply = LocalPlayer()
	for _, g in ipairs( ply:GetBodyGroups() ) do
		if g.name == "Glasses" or g.name == "Hat" then ply:SetBodygroup( g.id, 0 ) end
	end
	ply:SetupBones()
	local eye = ply:LookupBone( "Eye_L" )
	local m = eye and ply:GetBoneMatrix( eye )
	local height = m and ( m:GetTranslation().z - ply:GetPos().z ) or 50
	local look = ply:GetPos() + Vector( 0, 0, height - 5 )
	local ang = Angle( 0, ply:GetRenderAngles().y, 0 )
	render.PushRenderTarget( rt )
	render.Clear( 40, 40, 48, 255, true, true )
	render.RenderView( { origin = look + ang:Forward() * 62, angles = ang + Angle( 0, 180, 0 ), x = 0, y = 0, w = SIZE, h = SIZE,
		fov = close and 30 or 40, drawviewer = true, drawviewmodel = false, drawhud = false } )
end

local function finishMenu()
	local shot = 0
	local function capture( name, after )
		timer.Simple( 1.2, function()
			hook.Add( "PostRenderVGUI", "iftest_menu", function()
				hook.Remove( "PostRenderVGUI", "iftest_menu" )
				file.Write( "mimika/test/" .. name .. ".jpg",
					render.Capture( { format = "jpg", quality = 85, x = 0, y = 0, w = ScrW(), h = ScrH() } ) )
				if after then after() end
			end )
		end )
	end
	MIMIKA.OpenMenu()
	capture( "menu_1", function()
		MIMIKA.OpenMenu( 3 )
		capture( "menu_3", function()
			MIMIKA.Menu:Remove()
			log( "done" )
		end )
	end )
end

hook.Add( "PostRender", "iftest", function()
	local ply = LocalPlayer()
	if not ready then
		if not IsValid( ply ) or string.lower( ply:GetModel() or "" ) ~= MODEL then return end
		ready = true
		install()
		local prof = MIMIKA.GetProfile( ply )
		log( "profile A=%s brows=%s", util.TableToJSON( prof.mouth.A ), util.TableToJSON( prof.brows.up ) )
		for _, g in ipairs( ply:GetBodyGroups() ) do
			if ply:GetBodygroup( g.id ) ~= 0 then log( "bodygroup %s=%d", g.name, ply:GetBodygroup( g.id ) ) end
		end
		-- чужие постэффекты накапливают прошлый кадр, в тесте они не нужны
		for name in pairs( hook.GetTable().RenderScreenspaceEffects or {} ) do
				hook.Remove( "RenderScreenspaceEffects", name )
		end
		GAMEMODE.RenderScreenspaceEffects = function() end
		file.CreateDir( "mimika/test" )
		rt = GetRenderTarget( "iftest_rt", SIZE, SIZE )
		started = RealTime() + 4
		return
	end
	if not steps[ index ] or RealTime() < started then return end

	local s = steps[ index ]
	if not s.running then
		s.running = true
		s.until_ = RealTime() + s.seconds
		if index == 1 then
			log( "wrapper=%s names=%s flexes=%d skin=%d", tostring( MIMIKA.Wrapper ~= nil ),
				tostring( hook.Run( "HUDDrawTargetID" ) == false ), ply:GetFlexNum(), ply:GetSkin() )
		end
		s.setup()
	end

	close = s.name:find( "^gaze" ) ~= nil or s.name:find( "^blink" ) ~= nil or s.name:find( "^brows" ) ~= nil or s.name == "neutral"
	draw()
	if s.name == "auto" then
		local st = ply.MimikaState
		yaws[ #yaws + 1 ] = st.yaw
		if st.blinkAt ~= st.seen then st.seen = st.blinkAt blinks = blinks + 1 end
	end
	if RealTime() >= s.until_ then
		file.Write( "mimika/test/" .. s.name .. ".jpg", render.Capture( { format = "jpg", quality = 88, x = 0, y = 0, w = SIZE, h = SIZE } ) )
		if s.done then s.done() end
		index = index + 1
		if not steps[ index ] then
			render.PopRenderTarget()
			MIMIKA.TestGaze = nil
			finishMenu()
			return
		end
	end
	render.PopRenderTarget()
end )
