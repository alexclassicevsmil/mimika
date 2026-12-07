-- Живое лицо для съёмок: микрофон через mic.py, эмоции на кнопках, взгляд и моргание.
MIMIKA = MIMIKA or {}
MIMIKA.Profiles = MIMIKA.Profiles or {}

-- Профиль модели: lua/mimika/profiles/<имя>.lua вызывает MIMIKA.Register
function MIMIKA.Register( model, profile )
	profile.key = string.lower( model )
	MIMIKA.Profiles[ profile.key ] = profile
end

local profiles = file.Find( "mimika/profiles/*.lua", "LUA" )
local client = { "mimika/cl_profiles.lua", "mimika/cl_mic.lua", "mimika/cl_face.lua", "mimika/cl_menu.lua" }

if SERVER then
	AddCSLuaFile()
	for _, f in ipairs( profiles ) do AddCSLuaFile( "mimika/profiles/" .. f ) end
	for _, f in ipairs( client ) do AddCSLuaFile( f ) end
end

for _, f in ipairs( profiles ) do include( "mimika/profiles/" .. f ) end

if SERVER then
	include( "mimika/sv.lua" )
else
	for _, f in ipairs( client ) do include( f ) end
end
