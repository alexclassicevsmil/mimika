util.AddNetworkString( "mimika_voice" )
util.AddNetworkString( "mimika_rec" )
util.AddNetworkString( "mimika_state" )

-- запись у актёров включает только хост или суперадмин
concommand.Add( "mimika_rec", function( ply, _, args )
	if not IsValid( ply ) or not ( ply:IsListenServerHost() or ply:IsSuperAdmin() ) then return end
	net.Start( "mimika_rec" )
	net.WriteBool( args[ 1 ] == "1" )
	net.SendOmit( ply )
end )

-- 0 нет программы микрофона, 1 есть, 2 пишет: оператор видит это в меню
net.Receive( "mimika_state", function( _, ply ) ply:SetNW2Int( "MimikaMic", net.ReadUInt( 2 ) ) end )

-- Аддон Ржумена вместе с эмоцией меняет позу рук, а нужно только лицо
local function keepHands() hook.Remove( "Think", "EmotiguyEmotionHands" ) end
hook.Add( "InitPostEntity", "Mimika_Hands", keepHands )
timer.Simple( 1, keepHands )

-- bind <кнопка> "mimika_emote 3"
concommand.Add( "mimika_emote", function( ply, _, args )
	if not IsValid( ply ) then return end
	local n = math.Clamp( math.floor( tonumber( args[ 1 ] ) or 0 ), 0, 255 )
	ply:SetNW2Int( "MimikaEmo", n )

	local profile = MIMIKA.Profiles[ string.lower( ply:GetModel() or "" ) ]
	if not profile or not profile.bodygroup then return end
	local function set( name, value )
		local id = ply:FindBodygroupByName( name )
		if id >= 0 then ply:SetBodygroup( id, math.min( value, ply:GetBodygroupCount( id ) - 1 ) ) end
	end
	set( profile.bodygroup, n )
	-- детали прошлой эмоции (язык, слеза, нимб) снимаем, новые надеваем
	for name in pairs( ply.MimikaGroups or {} ) do set( name, 0 ) end
	ply.MimikaGroups = profile.emotions[ n ] and profile.emotions[ n ].groups
	for name, value in pairs( ply.MimikaGroups or {} ) do set( name, value ) end
end )

-- 0 сам, 1 в камеру, 2 прямо
concommand.Add( "mimika_gaze", function( ply, _, args )
	if IsValid( ply ) then ply:SetNW2Int( "MimikaGaze", math.Clamp( math.floor( tonumber( args[ 1 ] ) or 0 ), 0, 2 ) ) end
end )

hook.Add( "PlayerSpawn", "Mimika", function( ply ) ply:SetNW2Int( "MimikaEmo", 0 ) end )

net.Receive( "mimika_voice", function( _, ply )
	local now = RealTime()
	if now < ( ply.MimikaNext or 0 ) then return end
	ply.MimikaNext = now + 0.02

	local v = {}
	for i = 1, 7 do v[ i ] = net.ReadUInt( 8 ) end
	net.Start( "mimika_voice", true )
	net.WriteEntity( ply )
	for i = 1, 7 do net.WriteUInt( v[ i ], 8 ) end
	net.SendOmit( ply )
end )
