-- Читает data/mimika/mic.txt (пишет mic.py) и раздаёт свой рот остальным игрокам
local KEYS = { "loud", "A", "O", "U", "I", "E", "S" }
local voice = { loud = 0, A = 0, O = 0, U = 0, I = 0, E = 0, S = 0, rec = false, alive = false }
MIMIKA.Voice = voice

local lastSeq, lastChange, nextRead, nextSend, sentSound = nil, 0, 0, 0, false

local sentState, nextState = nil, 0
local function sendState()
	local state = voice.alive and ( voice.rec and 2 or 1 ) or 0
	if state == sentState and RealTime() < nextState then return end
	sentState, nextState = state, RealTime() + 3
	net.Start( "mimika_state" )
	net.WriteUInt( state, 2 )
	net.SendToServer()
end

hook.Add( "Think", "Mimika_Mic", function()
	local now = RealTime()
	if now < nextRead then return end
	nextRead = now + 1 / 90

	local raw = file.Read( "mimika/mic.txt", "DATA" )
	if raw then
		local seq, l, a, o, u, i, e, s, rec, seq2 =
			string.match( raw, "^IF (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d) (%d+)" )
		if seq and seq == seq2 and seq ~= lastSeq then
			-- первое чтение могло достаться от прошлого запуска, ждём движения номера
			if lastSeq then lastChange = now end
			lastSeq = seq
			for n, v in ipairs( { l, a, o, u, i, e, s } ) do voice[ KEYS[ n ] ] = tonumber( v ) / 255 end
			voice.rec = rec == "1"
		end
	end

	voice.alive = lastChange > 0 and now - lastChange < 0.5
	if not voice.alive then
		for _, k in ipairs( KEYS ) do voice[ k ] = 0 end
		voice.rec = false
	end

	if game.SinglePlayer() then return end
	sendState()
	if now < nextSend then return end
	if voice.loud <= 0 and not sentSound then return end
	nextSend = now + 0.04
	sentSound = voice.loud > 0
	net.Start( "mimika_voice", true )
	for _, k in ipairs( KEYS ) do net.WriteUInt( math.Round( voice[ k ] * 255 ), 8 ) end
	net.SendToServer()
end )

net.Receive( "mimika_voice", function()
	local ply = net.ReadEntity()
	if not IsValid( ply ) then return end
	local v = ply.MimikaVoice or {}
	for _, k in ipairs( KEYS ) do v[ k ] = net.ReadUInt( 8 ) / 255 end
	v.time = RealTime()
	ply.MimikaVoice = v
end )

function MIMIKA.VoiceOf( ent )
	if ent == LocalPlayer() then return voice end
	local v = ent.MimikaVoice
	if v and RealTime() - v.time < 0.4 then return v end
end

-- Оператор (хост) жмёт ] и [ в игре: запись включается и у актёров
function MIMIKA.IsOperator()
	local ply = LocalPlayer()
	return not game.SinglePlayer() and IsValid( ply ) and ply:IsSuperAdmin()
end

-- без актёров с микрофоном [ и ] живут как обычно
function MIMIKA.HasActors()
	if not MIMIKA.IsOperator() then return false end
	for _, p in ipairs( player.GetHumans() ) do
		if p ~= LocalPlayer() and p:GetNW2Int( "MimikaMic", 0 ) > 0 then return true end
	end
	return false
end

local wasStart, wasStop = false, false
hook.Add( "Think", "Mimika_Record", function()
	if not MIMIKA.HasActors() then return end
	local start, stop = input.IsButtonDown( KEY_RBRACKET ), input.IsButtonDown( KEY_LBRACKET )
	if start and not wasStart then RunConsoleCommand( "mimika_rec", "1" ) end
	if stop and not wasStop then RunConsoleCommand( "mimika_rec", "0" ) end
	wasStart, wasStop = start, stop
end )

local ordered = false
net.Receive( "mimika_rec", function()
	ordered = net.ReadBool()
	file.CreateDir( "mimika" )
	file.Write( "mimika/rec.txt", os.time() .. "." .. math.floor( RealTime() * 1000 ) .. " " .. ( ordered and "1" or "0" ) )
end )

-- актёр видит, что его пишут
hook.Add( "HUDPaint", "Mimika_Rec", function()
	if ordered and voice.rec then
		draw.SimpleTextOutlined( "● REC", "DermaLarge", ScrW() - 30, 30, Color( 255, 70, 70 ), TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP, 1, color_black )
	end
end )
