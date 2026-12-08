-- Морфы рта и эмоций, моргание, брови, взгляд
local cvEnable = CreateClientConVar( "mimika_enable", "1", true, false )
local cvPower = CreateClientConVar( "mimika_mouth", "1", true, false )
-- модели без готового профиля (Джимен и прочие) открывают рот слабее, у них свой размах
local cvOther = CreateClientConVar( "mimika_mouth_other", "2.5", true, false )

local EYE_YAW, EYE_PITCH = 26, 17
local EMOTIGUY_HOOK = "EmotiguyFace"

local function approach( cur, target, rate, dt )
	return cur + ( target - cur ) * ( 1 - math.exp( -rate * dt ) )
end

local function newState( ent, profile )
	local st = {
		model = ent:GetModel(), generation = MIMIKA.Generation, profile = profile,
		ids = {}, cur = {}, rate = {}, last = RealTime(), frame = -1,
		nextBlink = RealTime() + math.Rand( 1, 3 ), blinkAt = -10, phase = math.Rand( 0, 100 ),
		focus = "aim", focusUntil = 0, saccadeAt = 0, jy = 0, jp = 0, yaw = 0, pitch = 0, avg = 0,
	}
	local function manage( flex, rate )
		for name in pairs( flex or {} ) do
			local id = ent:GetFlexIDByName( name )
			if id then
				st.ids[ name ] = id
				st.cur[ name ] = st.cur[ name ] or 0
				st.rate[ name ] = math.max( st.rate[ name ] or 0, rate )
			end
		end
	end
	for _, e in ipairs( profile.emotions ) do manage( e.flex, 11 ) end
	for _, f in pairs( profile.mouth ) do manage( f, 30 ) end
	for _, f in pairs( profile.brows ) do manage( f, 14 ) end
	for _, f in pairs( profile.blink ) do manage( f, 60 ) end

	local eyes = profile.eyes
	if eyes and eyes.bones then
		st.refBone = ent:LookupBone( eyes.ref )
		st.eyeBones = {}
		for _, name in ipairs( eyes.bones ) do st.eyeBones[ #st.eyeBones + 1 ] = ent:LookupBone( name ) end
		if not st.refBone then st.eyeBones = nil end
	end
	return st
end

-- Начало координат лица и его оси
local function headFrame( ent, st )
	if st.eyeBones then
		local ref = ent:GetBoneMatrix( st.refBone )
		if not ref then return end
		local ang = ref:GetAngles()
		local center, n = Vector(), 0
		for _, b in ipairs( st.eyeBones ) do
			local m = ent:GetBoneMatrix( b )
			if m then center:Add( m:GetTranslation() ) n = n + 1 end
		end
		if n == 0 then return end
		center:Div( n )
		return center,
			LocalToWorld( Vector( 0, 0, 1 ), angle_zero, vector_origin, ang ),
			LocalToWorld( Vector( 1, 0, 0 ), angle_zero, vector_origin, ang ),
			LocalToWorld( Vector( 0, 1, 0 ), angle_zero, vector_origin, ang )
	end
	local att = ent:LookupAttachment( "eyes" )
	local data = att and att > 0 and ent:GetAttachment( att )
	if not data then return end
	return data.Pos, data.Ang:Forward(), -data.Ang:Right(), data.Ang:Up()
end

local function inView( center, fwd, pos )
	local d = pos - center
	d:Normalize()
	return d:Dot( fwd ) > 0.6
end

local function lookPoint( ent, st, now, center, fwd )
	local mode = ent:GetNW2Int( "MimikaGaze", 0 )
	local camera = EyePos()
	local camOk = camera:DistToSqr( center ) > 400 and inView( center, fwd, camera )

	if mode == 1 and camOk then return camera, true end
	local aim = center + ( ent:IsPlayer() and ent:EyeAngles():Forward() or fwd ) * 200
	if mode == 2 then return aim, true end

	if now > st.focusUntil then
		st.focusUntil = now + math.Rand( 1.2, 3.5 )
		local r = math.random()
		st.focus = r < 0.5 and "aim" or r < 0.8 and "camera" or "other"
		st.other = nil
		if st.focus == "other" then
			local best = 400 * 400
			for _, p in ipairs( player.GetAll() ) do
				local d = p ~= ent and p:Alive() and p:EyePos():DistToSqr( center )
				if d and d < best and inView( center, fwd, p:EyePos() ) then st.other, best = p, d end
			end
		end
	end

	if st.focus == "camera" and camOk then return camera end
	if st.focus == "other" and IsValid( st.other ) then return st.other:EyePos() end
	return aim
end

local function updateGaze( ent, st, now, dt, emotion )
	local center, fwd, left, up = headFrame( ent, st )
	if not center then return end

	local point, steady = lookPoint( ent, st, now, center, fwd )
	local d = point - center
	local x, y, z = d:Dot( fwd ), d:Dot( left ), d:Dot( up )
	local yaw, pitch = 0, 0
	if x > 0 then
		yaw = math.deg( math.atan2( y, x ) )
		pitch = math.deg( math.atan2( z, math.sqrt( x * x + y * y ) ) )
	end

	-- цель далеко сбоку: смотрим прямо, а не косим в край
	if math.abs( yaw ) > 50 then yaw, pitch = 0, 0 end

	-- мелкие скачки глаз и редкие взгляды в сторону
	if now > st.saccadeAt then
		local glance = math.random() < 0.08
		local old = st.jy
		st.jy = glance and math.Rand( -20, 20 ) or math.Rand( -4, 4 )
		st.jp = glance and math.Rand( -8, 8 ) or math.Rand( -2.5, 2.5 )
		st.saccadeAt = now + ( glance and math.Rand( 0.3, 0.7 ) or math.Rand( 0.3, 1.6 ) )
		if math.abs( st.jy - old ) > 12 and math.random() < 0.4 then st.nextBlink = now end
	end
	local jitter = steady and 0.3 or 1

	yaw = math.Clamp( yaw + st.jy * jitter, -EYE_YAW, EYE_YAW )
	pitch = math.Clamp( pitch + st.jp * jitter, -EYE_PITCH, EYE_PITCH )
	if emotion and emotion.nogaze then yaw, pitch = 0, 0 end
	if MIMIKA.TestGaze then yaw, pitch = MIMIKA.TestGaze[ 1 ], MIMIKA.TestGaze[ 2 ] end

	st.yaw = approach( st.yaw, yaw, 32, dt )
	st.pitch = approach( st.pitch, pitch, 32, dt )

	if not st.eyeBones and ent.SetEyeTarget then
		local p, a = math.rad( st.pitch ), math.rad( st.yaw )
		local dir = fwd * ( math.cos( p ) * math.cos( a ) ) + left * ( math.cos( p ) * math.sin( a ) ) + up * math.sin( p )
		ent:SetEyeTarget( center + dir * 100 )
	end
end

local function blinkValue( st, now )
	if now >= st.nextBlink then
		st.blinkAt = now
		st.nextBlink = now + ( math.random() < 0.15 and 0.28 or math.Rand( 2, 5.5 ) )
	end
	local t = now - st.blinkAt
	if t < 0.06 then return t / 0.06 end
	if t < 0.09 then return 1 end
	if t < 0.2 then return 1 - ( t - 0.09 ) / 0.11 end
	return 0
end

local function compute( ent, st )
	local now = RealTime()
	local dt = math.Clamp( now - st.last, 0, 0.1 )
	st.last = now

	local profile = st.profile
	local emotion = profile.emotions[ MIMIKA.EmoteOf( ent, profile ) ]
	local voice = MIMIKA.VoiceOf( ent )
	local open = voice and voice.loud or 0
	local target = {}

	local function add( flex, k, limit )
		for name, w in pairs( flex or {} ) do
			if st.ids[ name ] then target[ name ] = math.min( limit or 1, ( target[ name ] or 0 ) + w * k ) end
		end
	end

	if emotion then add( emotion.flex, 1 - 0.25 * open ) end

	if open > 0 then
		-- квадрат долей: одна форма рта главная, а не каша из пяти
		local sum = 0
		for _, k in ipairs( { "A", "O", "U", "I", "E" } ) do sum = sum + voice[ k ] ^ 2 end
		-- размах больше 1 тянет морфы дальше их нормы
		local mult = ( profile.bodygroup and cvPower or cvOther ):GetFloat()
		local power, limit = mult * ( 0.25 + 0.75 * open ), math.max( 1, mult )
		if sum > 0 then
			local share = 1 - voice.S
			for _, k in ipairs( { "A", "O", "U", "I", "E" } ) do
				add( profile.mouth[ k ], voice[ k ] ^ 2 / sum * share * power, limit )
			end
		end
		add( profile.mouth.S, voice.S * power, limit )
		add( profile.mouth.yell, math.Clamp( ( open - 0.93 ) * 14, 0, 1 ), limit )
	end

	-- брови: подскакивают на ударных слогах и чуть живут в тишине
	st.avg = approach( st.avg, open, 2, dt )
	local accent = math.Clamp( ( open - st.avg ) * 2.5, 0, 1 )
	local idle = math.max( 0, math.sin( now * 0.37 + st.phase ) * math.sin( now * 0.91 + st.phase * 2 ) )
	add( profile.brows.up, accent * 0.6 + idle * 0.25 )

	for name in pairs( st.ids ) do
		st.cur[ name ] = approach( st.cur[ name ], target[ name ] or 0, st.rate[ name ], dt )
	end

	updateGaze( ent, st, now, dt, emotion )

	local blink = blinkValue( st, now )
	if st.pitch < -4 then blink = math.max( blink, ( -st.pitch - 4 ) / EYE_PITCH * 0.35 ) end -- веки идут за взглядом вниз
	st.blink = ( emotion and emotion.noblink ) and 0 or blink
end

local function eyeBones( ent )
	local st = ent.MimikaState
	if not st or not st.eyeBones or not cvEnable:GetBool() or RealTime() - st.last > 0.5 then return end
	local ref = ent:GetBoneMatrix( st.refBone )
	if not ref then return end
	local ang = ref:GetAngles()
	local left = LocalToWorld( Vector( 1, 0, 0 ), angle_zero, vector_origin, ang )
	local up = LocalToWorld( Vector( 0, 1, 0 ), angle_zero, vector_origin, ang )
	for _, b in ipairs( st.eyeBones ) do
		local m = ent:GetBoneMatrix( b )
		if m then
			local a = m:GetAngles()
			a:RotateAroundAxis( left, -st.pitch )
			a:RotateAroundAxis( up, st.yaw )
			m:SetAngles( a )
			ent:SetBoneMatrix( b, m )
		end
	end
end

function MIMIKA.Face( ent )
	if not cvEnable:GetBool() then return end
	local st = ent.MimikaState
	if not st or st.model ~= ent:GetModel() or st.generation ~= MIMIKA.Generation then
		local profile = MIMIKA.GetProfile( ent )
		if not profile then return end
		st = newState( ent, profile )
		ent.MimikaState = st
		if st.eyeBones and not ent.MimikaEyeCallback then
			ent.MimikaEyeCallback = ent:AddCallback( "BuildBonePositions", eyeBones )
		end
	end

	if st.frame ~= FrameNumber() then
		st.frame = FrameNumber()
		compute( ent, st )
	end

	-- чужие аддоны ставят игроку усиление морфов (видел 1.8), от него эмоции рвут лицо
	ent:SetFlexScale( 1 )
	for name, id in pairs( st.ids ) do ent:SetFlexWeight( id, st.cur[ name ] ) end

	local blink = st.blink or 0
	for _, side in pairs( st.profile.blink ) do
		for name, w in pairs( side ) do
			local id = st.ids[ name ]
			if id then ent:SetFlexWeight( id, math.max( st.cur[ name ], blink * w ) ) end
		end
	end

	if MIMIKA.Override and ent == LocalPlayer() then
		for name, w in pairs( MIMIKA.Override ) do
			local id = ent:GetFlexIDByName( name )
			if id then ent:SetFlexWeight( id, w ) end
		end
	end
end

-- Аддон Ржумена выставляет лицо в своём PrePlayerDraw. Наше должно идти строго после него,
-- а порядок хуков не гарантирован, поэтому оборачиваем его функцию.
local function install()
	local theirs = ( hook.GetTable().PrePlayerDraw or {} )[ EMOTIGUY_HOOK ]
	if theirs and theirs ~= MIMIKA.Wrapper then
		MIMIKA.Wrapper = function( ply )
			theirs( ply )
			MIMIKA.Face( ply )
		end
		hook.Add( "PrePlayerDraw", EMOTIGUY_HOOK, MIMIKA.Wrapper )
	end
end

hook.Add( "InitPostEntity", "Mimika", install )
timer.Simple( 1, install )

hook.Add( "PrePlayerDraw", "Mimika", function( ply )
	local wrapped = MIMIKA.Wrapper and ( hook.GetTable().PrePlayerDraw or {} )[ EMOTIGUY_HOOK ] == MIMIKA.Wrapper
	if wrapped and string.find( string.lower( ply:GetModel() or "" ), "emotiguy_requiem", 1, true ) then return end
	MIMIKA.Face( ply )
end )
