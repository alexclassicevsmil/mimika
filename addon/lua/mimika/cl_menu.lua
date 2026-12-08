-- Меню (иконка «Лицо» в контекстном меню C или mimika_menu), кнопки эмоций, скрытие имён
local cvNames = CreateClientConVar( "mimika_hidenames", "1", true, false )
local BINDS = "mimika/binds.json"

local binds = util.JSONToTable( file.Read( BINDS, "DATA" ) or "" ) or {}

local function saveBinds()
	file.CreateDir( "mimika" )
	file.Write( BINDS, util.TableToJSON( binds, true ) )
end

-- кнопки хранятся отдельно для каждой модели: у всех свой набор эмоций
local function bindsFor( profile )
	binds.models = binds.models or {}
	binds.models[ profile.key ] = binds.models[ profile.key ] or {}
	return binds.models[ profile.key ]
end

local function setEmote( profile, n )
	if MIMIKA.EmoteOf( LocalPlayer(), profile ) == n then n = 0 end
	RunConsoleCommand( "mimika_emote", tostring( n ) )
end

local held = {}
local function pressed( id, key )
	local now = key and key > 0 and input.IsButtonDown( key ) or false
	local was = held[ id ]
	held[ id ] = now
	return now and not was
end

hook.Add( "Think", "Mimika_Binds", function()
	local ply = LocalPlayer()
	if not IsValid( ply ) then return end
	if vgui.CursorVisible() or gui.IsGameUIVisible() or gui.IsConsoleVisible() or ply:IsTyping() then return end
	local profile = MIMIKA.GetProfile( ply )
	if not profile then return end

	for name, key in pairs( bindsFor( profile ) ) do
		local n = tonumber( string.sub( name, 2 ) )
		if pressed( name, key ) then setEmote( profile, n ) end
	end
	if pressed( "gaze", binds.gaze ) then
		RunConsoleCommand( "mimika_gaze", ply:GetNW2Int( "MimikaGaze", 0 ) == 1 and "0" or "1" )
	end
end )

hook.Add( "HUDDrawTargetID", "Mimika_Names", function()
	if cvNames:GetBool() then return false end
end )

-- [ и ] заняты записью OBS: оружие от них не переключаем (колесо мыши работает как раньше)
hook.Add( "PlayerBindPress", "Mimika_RecordKeys", function( _, bind )
	if not ( MIMIKA.Voice.alive or MIMIKA.HasActors() ) then return end
	if ( bind == "invprev" and input.IsKeyDown( KEY_LBRACKET ) ) or ( bind == "invnext" and input.IsKeyDown( KEY_RBRACKET ) ) then
		return true
	end
end )

local function binder( parent, key, onChange )
	local b = vgui.Create( "DBinder", parent )
	b:SetValue( key or 0 )
	b:SetWide( 110 )
	b.OnChange = function( _, k ) onChange( k ) end
	return b
end

local function emotesTab( sheet, profile )
	local panel = vgui.Create( "DScrollPanel", sheet )

	local function row( label, key, onKey, onClick )
		local r = panel:Add( "DPanel" )
		r:Dock( TOP )
		r:DockMargin( 0, 0, 0, 2 )
		r:SetTall( 24 )
		r:SetPaintBackground( false )
		local b = binder( r, key, onKey )
		b:Dock( RIGHT )
		local btn = vgui.Create( "DButton", r )
		btn:Dock( FILL )
		btn:SetText( label )
		btn.DoClick = onClick
		return btn
	end

	row( "Смотреть в камеру", binds.gaze, function( k ) binds.gaze = k saveBinds() end, function()
		RunConsoleCommand( "mimika_gaze", LocalPlayer():GetNW2Int( "MimikaGaze", 0 ) == 1 and "0" or "1" )
	end )
	row( "Без эмоции", bindsFor( profile ).e0, function( k ) bindsFor( profile ).e0 = k saveBinds() end, function()
		RunConsoleCommand( "mimika_emote", "0" )
	end )

	for i, e in ipairs( profile.emotions ) do
		local name = "e" .. i
		local btn = row( i .. ". " .. e.name, bindsFor( profile )[ name ],
			function( k ) bindsFor( profile )[ name ] = ( k > 0 ) and k or nil saveBinds() end,
			function() setEmote( profile, i ) end )
		btn.Think = function( self )
			self:SetTextColor( MIMIKA.EmoteOf( LocalPlayer(), profile ) == i and Color( 20, 130, 50 ) or nil )
		end
	end
	return panel
end

local function settingsTab( sheet )
	local panel = vgui.Create( "DForm", sheet )
	panel:SetName( "" )
	panel:CheckBox( "Живое лицо", "mimika_enable" )
	panel:CheckBox( "Скрывать имена игроков", "mimika_hidenames" )
	panel:NumSlider( "Рот: Ржумен", "mimika_mouth", 0.3, 3, 2 )
	panel:NumSlider( "Рот: другие модели", "mimika_mouth_other", 0.5, 8, 2 )

	local gaze = panel:ComboBox( "Взгляд" )
	local names = { [ 0 ] = "Сам", "В камеру", "Куда целюсь" }
	for i = 0, 2 do gaze:AddChoice( names[ i ], i, LocalPlayer():GetNW2Int( "MimikaGaze", 0 ) == i ) end
	gaze.OnSelect = function( _, _, _, i ) RunConsoleCommand( "mimika_gaze", tostring( i ) ) end

	local mic = panel:Help( "" )
	mic.Think = function( self )
		local v = MIMIKA.Voice
		local text = not v.alive and "Микрофон: не запущен"
			or ( "Микрофон: " .. math.Round( v.loud * 100 ) .. "%" .. ( v.rec and "   ● REC" or "" ) )
		if MIMIKA.IsOperator() then
			local states = { [ 0 ] = "нет микрофона", "микрофон готов", "● REC" }
			for _, p in ipairs( player.GetHumans() ) do
				if p ~= LocalPlayer() then text = text .. "\n" .. p:Nick() .. ": " .. states[ p:GetNW2Int( "MimikaMic", 0 ) ] end
			end
		end
		self:SetText( text )
	end
	return panel
end

-- Своя разметка для любой модели: крутим морфы и говорим, что это
local TARGETS = {
	{ "Эмоция", "emotion" }, { "Рот: А", "mouth", "A" }, { "Рот: О", "mouth", "O" }, { "Рот: У", "mouth", "U" },
	{ "Рот: И", "mouth", "I" }, { "Рот: Э", "mouth", "E" }, { "Рот: С", "mouth", "S" },
	{ "Веко левое", "blink", "L" }, { "Веко правое", "blink", "R" }, { "Брови вверх", "brows", "up" },
}

local function modelTab( sheet, frame, profile )
	local ply = LocalPlayer()
	local model = ply:GetModel()
	local panel = vgui.Create( "DPanel", sheet )
	panel:SetPaintBackground( false )
	local values = {}

	local preview = vgui.Create( "DModelPanel", panel )
	preview:Dock( LEFT )
	preview:SetWide( 250 )
	preview:SetModel( model )
	local ent = preview.Entity
	if IsValid( ent ) then
		for i = 0, ply:GetNumBodyGroups() - 1 do ent:SetBodygroup( i, ply:GetBodygroup( i ) ) end
		ent:SetSkin( ply:GetSkin() )
		local att = ent:LookupAttachment( "eyes" )
		local eyes = att > 0 and ent:GetAttachment( att ).Pos or Vector( 0, 0, 64 )
		preview:SetLookAt( eyes )
		preview:SetCamPos( eyes + Vector( 55, 0, 0 ) )
		preview:SetFOV( 45 )
	end
	preview.LayoutEntity = function() end
	preview.DrawModel = function( self )
		local e = self.Entity
		for i = 0, e:GetFlexNum() - 1 do e:SetFlexWeight( i, values[ e:GetFlexName( i ) ] or 0 ) end
		e:DrawModel()
	end

	local right = vgui.Create( "DPanel", panel )
	right:Dock( FILL )
	right:DockMargin( 8, 0, 0, 0 )
	right:SetPaintBackground( false )

	local bottom = vgui.Create( "DPanel", right )
	bottom:Dock( BOTTOM )
	bottom:SetTall( 80 )
	bottom:SetPaintBackground( false )

	local target = vgui.Create( "DComboBox", bottom )
	target:Dock( TOP )
	for i, t in ipairs( TARGETS ) do target:AddChoice( t[ 1 ], i, i == 1 ) end

	local name = vgui.Create( "DTextEntry", bottom )
	name:Dock( TOP )
	name:DockMargin( 0, 3, 0, 0 )
	name:SetPlaceholderText( "Название эмоции" )

	local buttons = vgui.Create( "DPanel", bottom )
	buttons:Dock( FILL )
	buttons:SetPaintBackground( false )

	local list = vgui.Create( "DScrollPanel", right )
	list:Dock( FILL )
	local sliders = {}
	for i = 0, ply:GetFlexNum() - 1 do
		local flex = ply:GetFlexName( i )
		local s = list:Add( "DNumSlider" )
		s:Dock( TOP )
		s:SetText( flex )
		s:SetMinMax( 0, 1 )
		s:SetValue( 0 ) -- иначе ползунок встаёт на середину
		s:SetDark( true )
		s.OnValueChanged = function( _, v ) values[ flex ] = v > 0.005 and math.Round( v, 2 ) or nil end
		sliders[ #sliders + 1 ] = s
	end

	local function button( label, dock, click )
		local b = vgui.Create( "DButton", buttons )
		b:Dock( dock )
		b:SetWide( 100 )
		b:SetText( label )
		b.DoClick = click
	end

	local function reopen()
		frame:Close()
		timer.Simple( 0.1, function() MIMIKA.OpenMenu( 3 ) end )
	end

	button( "Сохранить", RIGHT, function()
		local _, i = target:GetSelected()
		local t = TARGETS[ i or 1 ]
		local user = MIMIKA.LoadUser( model )
		if t[ 2 ] == "emotion" then
			if not next( values ) then return end
			-- у обычных моделей свои эмоции заменяют угаданные, поэтому сначала переносим угаданные
			if not profile.bodygroup and #user.emotions == 0 then user.emotions = table.Copy( profile.emotions ) end
			local title = string.Trim( name:GetValue() )
			if title == "" then title = "Эмоция " .. ( #user.emotions + 1 ) end
			user.emotions[ #user.emotions + 1 ] = { name = title, flex = table.Copy( values ) }
		else
			user[ t[ 2 ] ][ t[ 3 ] ] = next( values ) and table.Copy( values ) or nil
		end
		MIMIKA.SaveUser( model, user )
		reopen()
	end )
	button( "Обнулить", LEFT, function()
		for _, s in ipairs( sliders ) do s:SetValue( 0 ) end
		values = {}
	end )
	button( "Удалить своё", LEFT, function()
		Derma_Query( "Удалить свою разметку этой модели?", "Мимика", "Удалить", function()
			MIMIKA.SaveUser( model, { emotions = {}, mouth = {}, blink = {}, brows = {} } )
			reopen()
		end, "Отмена" )
	end )
	return panel
end

function MIMIKA.OpenMenu( tab )
	if IsValid( MIMIKA.Menu ) then MIMIKA.Menu:Remove() end
	local profile = MIMIKA.GetProfile( LocalPlayer() )

	local frame = vgui.Create( "DFrame" )
	MIMIKA.Menu = frame
	frame:SetSize( 640, math.min( 640, ScrH() - 80 ) )
	frame:Center()
	frame:SetTitle( "Мимика: " .. ( profile and profile.name or "у модели нет морфов" ) )
	frame:MakePopup()

	local sheet = vgui.Create( "DPropertySheet", frame )
	sheet:Dock( FILL )
	if profile then sheet:AddSheet( "Эмоции", emotesTab( sheet, profile ) ) end
	sheet:AddSheet( "Настройки", settingsTab( sheet ) )
	if profile then
		sheet:AddSheet( "Разметка", modelTab( sheet, frame, profile ) )
		local item = tab and sheet:GetItems()[ tab ]
		if item then sheet:SetActiveTab( item.Tab ) end
	end
end

concommand.Add( "mimika_menu", function() MIMIKA.OpenMenu() end )

list.Set( "DesktopWindows", "Mimika", {
	title = "Мимика",
	icon = "icon64/playermodel.png",
	init = function( icon, window )
		window:Remove()
		MIMIKA.OpenMenu()
	end,
} )
