-- Кадры для мастерской (запуск: sh tools/selftest.sh shots, затем python tools/media.py)
local MODEL = "models/player/ganimator/emotiguy_requiem_seatfix.mdl"
local function log( ... ) print( "[IFTEST] " .. string.format( ... ) ) end

if SERVER then
	AddCSLuaFile()
	-- таймер, а не PlayerSpawn: чужой аддон может оборвать цепочку хуков
	timer.Create( "iftest_model", 0.5, 0, function()
		for _, ply in ipairs( player.GetHumans() ) do
			if ply:Alive() and string.lower( ply:GetModel() or "" ) ~= MODEL then
				ply:SetModel( MODEL )
				ply:SetSkin( 0 )
				for _, g in ipairs( ply:GetBodyGroups() ) do ply:SetBodygroup( g.id, 0 ) end
				ply:StripWeapons()
				ply:Freeze( true )
			end
		end
	end )
	return
end

hook.Add( "GetMotionBlurValues", "iftest", function() return 0, 0, 0, 0 end )

local steps, index, startAt, wide = {}, 1, nil, nil
local function step( name, kind, override, emote )
	steps[ #steps + 1 ] = { name = name, kind = kind, override = override or {}, emote = emote or 0 }
end

step( "talk", "wide", { MouthYell = 1, MouthSpeak = 0.4, BrowsUpDownL = -0.9, BrowsUpDownR = -0.9, EyesWide = 0.5 } )
for _, n in ipairs( { 1, 3, 6, 18, 20, 21, 31, 35 } ) do step( "emo_" .. n, "square", nil, n ) end

local function shoot( s )
	local ply = LocalPlayer()
	ply:SetupBones()
	local eye = ply:GetBoneMatrix( ply:LookupBone( "Eye_L" ) )
	local height = eye and ( eye:GetTranslation().z - ply:GetPos().z ) or 50
	local look = ply:GetPos() + Vector( 0, 0, height - 7 )
	local ang = Angle( 0, ply:GetRenderAngles().y, 0 )
	-- всегда рисуем во весь размер экрана: в маленький буфер графические аддоны примешивают мусор
	local w, h = ScrW(), ScrH()
	render.PushRenderTarget( wide )
	render.Clear( 0, 0, 0, 255, true, true )
	render.RenderView( { origin = look + ang:Forward() * ( s.kind == "wide" and 98 or 116 ), angles = ang + Angle( 0, 180, 0 ),
		x = 0, y = 0, w = w, h = h, fov = 40, drawviewer = true, drawviewmodel = false, drawhud = false } )
	if s.done then
		local cw = s.kind == "wide" and w or h
		file.Write( "mimika/test/" .. s.name .. ".png", render.Capture( { format = "png", x = ( w - cw ) / 2, y = 0, w = cw, h = h, alpha = false } ) )
	end
	render.PopRenderTarget()
end

-- иконка: модель на зелёном, фон потом вырезается
local function icon()
	local ent = ClientsideModel( MODEL )
	ent:SetNoDraw( true )
	ent:SetPos( Vector( 0, 0, 0 ) )
	ent:SetAngles( angle_zero )
	ent:SetupBones()
	local eye = ent:GetBoneMatrix( ent:LookupBone( "Eye_L" ) )
	local look = Vector( 0, 0, ( eye and eye:GetTranslation().z or 50 ) - 6 )
	local rt = GetRenderTarget( "iftest_icon", 1024, 1024 )
	render.PushRenderTarget( rt )
	render.Clear( 0, 255, 0, 255, true, true )
	cam.Start3D( look + Vector( 78, 0, 0 ), Angle( 0, 180, 0 ), 30, 0, 0, 1024, 1024 )
		render.SuppressEngineLighting( true )
		render.ResetModelLighting( 0.55, 0.55, 0.6 )
		render.SetModelLighting( BOX_FRONT, 1.05, 1, 0.95 )
		render.SetModelLighting( BOX_TOP, 1.2, 1.15, 1.05 )
		render.SetModelLighting( BOX_BOTTOM, 0.3, 0.27, 0.35 )
		local want = { MouthYell = 0.8, MouthSpeak = 0.2, WinkR = 1, BrowsUpDownL = -0.8 }
		for i = 0, ent:GetFlexNum() - 1 do ent:SetFlexWeight( i, want[ ent:GetFlexName( i ) ] or 0 ) end
		ent:DrawModel()
		render.SuppressEngineLighting( false )
	cam.End3D()
	file.Write( "mimika/test/icon.png", render.Capture( { format = "png", x = 0, y = 0, w = 1024, h = 1024, alpha = false } ) )
	render.PopRenderTarget()
	ent:Remove()
end

local function menu()
	MIMIKA.OpenMenu()
	timer.Simple( 1.5, function()
		hook.Add( "PostRenderVGUI", "iftest_menu", function()
			hook.Remove( "PostRenderVGUI", "iftest_menu" )
			local x, y = MIMIKA.Menu:GetPos()
			local w, h = MIMIKA.Menu:GetSize()
			file.Write( "mimika/test/menu.png", render.Capture( { format = "png", x = x, y = y, w = w, h = h, alpha = false } ) )
			MIMIKA.Menu:Remove()
			log( "done" )
		end )
	end )
end

hook.Add( "PostRender", "iftest", function()
	local ply = LocalPlayer()
	if not startAt then
		if not IsValid( ply ) or string.lower( ply:GetModel() or "" ) ~= MODEL then return end
		startAt = RealTime() + 5
		file.CreateDir( "mimika/test" )
		wide = GetRenderTarget( "iftest_wide", ScrW(), ScrH() )
		for name in pairs( hook.GetTable().RenderScreenspaceEffects or {} ) do hook.Remove( "RenderScreenspaceEffects", name ) end
		GAMEMODE.RenderScreenspaceEffects = function() end
		MIMIKA.VoiceOf = function() end
		return
	end
	if RealTime() < startAt or not steps[ index ] then return end

	local s = steps[ index ]
	if not s.until_ then
		s.until_ = RealTime() + 1.2
		MIMIKA.Override, MIMIKA.TestGaze = s.override, { 0, 0 }
		-- морфы прошлого кадра (EyesWide и прочие вне аддона) сами не сбрасываются
		for i = 0, ply:GetFlexNum() - 1 do ply:SetFlexWeight( i, 0 ) end
		RunConsoleCommand( "mimika_emote", tostring( s.emote ) )
		if index == 1 then
			log( "wrapper=%s flexes=%d micfile=%s", tostring( MIMIKA.Wrapper ~= nil ), ply:GetFlexNum(), tostring( file.Exists( "mimika/mic.txt", "DATA" ) ) )
		end
	end
	-- моргание не должно попасть в кадр
	if ply.MimikaState then ply.MimikaState.nextBlink = RealTime() + 10 ply.MimikaState.blinkAt = -10 end
	s.done = RealTime() >= s.until_
	shoot( s )
	if s.done then
		index = index + 1
		if not steps[ index ] then
			MIMIKA.Override, MIMIKA.TestGaze = nil, nil
			RunConsoleCommand( "mimika_emote", "0" )
			icon()
			menu()
		end
	end
end )
