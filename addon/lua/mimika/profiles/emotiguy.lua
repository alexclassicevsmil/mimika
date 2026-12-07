-- Ржумен: https://steamcommunity.com/sharedfiles/filedetails/?id=3852171661
-- Порядок эмоций = номера bodygroup "Emotion". noblink: веки уже заняты эмоцией. nogaze: глаза заняты.
-- groups: деталь лица, которая включается вместе с эмоцией. flex: добавка к морфу эмоции.
local list = {
	{ "Улыбка", "Smile" }, { "Ангелок", "Angelic", noblink = true, groups = { [ "Angel Halo" ] = 1 } }, { "Злой", "Angry" },
	{ "Оскал", "Baring_Teeth" }, { "Не понял", "Confused" }, { "Плачет", "Crying", groups = { Tear = 1 } },
	{ "Разочарован", "Disappointed" }, { "Закатил глаза", "Eye_rolling", nogaze = true }, { "Жарко", "Hot" },
	{ "Хз", "I_Dont_Know" }, { "Ботан", "Nerd" }, { "Разинул рот", "Open_Mouthed" },
	{ "Грусть", "Sad" }, { "Сарказм", "Sarcastic" }, { "Тсс", "Shh_Dont_Tell", flex = { BrowsUpDownL = 0.35, BrowsUpDownR = 0.35 } },
	{ "Тошнит", "Sick" }, { "Сонный", "Sleepy", noblink = true }, { "Удивлён", "Surprised", k = 0.75, flex = { BrowsUpDownL = 0.7, BrowsUpDownR = 0.7 } },
	{ "Думает", "Thinking" }, { "Язык", "Tongue_Out", groups = { Tongue = 2 } }, { "Подмигнул", "Wink", noblink = true },
	{ "Проклятый", "Cursed" }, { "За пивком", "HaveABeer" }, { "Ухмылка", "Smirk" },
	{ "Лыба", "Grin" }, { "Улыбка 2", "Smile2" }, { "Хмурый", "Frown" },
	{ "Плачет 2", "Crying2", groups = { Tear = 1 } }, { "Недоволен", "Displeased" }, { "Умоляет", "Pleading" },
	{ "ZAMN", "ZAMN" }, { "Тревожные глаза", "WorriedEyes" }, { "Злые глаза", "AngryEyes" },
	{ "Nut", "Nut" }, { "Тролль", "Troll" },
}

local emotions = {}
for i, e in ipairs( list ) do
	local flex = e.flex or {}
	flex[ e[ 2 ] ] = e.k or 1
	emotions[ i ] = { name = e[ 1 ], flex = flex, groups = e.groups, noblink = e.noblink, nogaze = e.nogaze }
end

MIMIKA.Register( "models/player/ganimator/emotiguy_requiem_seatfix.mdl", {
	name = "Ржумен",
	bodygroup = "Emotion",
	emotions = emotions,
	mouth = {
		A = { MouthYell = 1, MouthSpeak = 0.35 },
		O = { MouthO = 1 },
		U = { MouthO = 0.75, PuckerLipsOO = 0.3 },
		I = { StretchLips = 1, PartLips = 1 },
		E = { MouthSpeak = 0.9, StretchLips = 0.8 },
		S = { PartLips = 0.85, StretchLips = 0.5 },
		yell = { MouthYell = 0.4 },
	},
	blink = { L = { BlinkL = 1.05 }, R = { BlinkR = 1.05 } },
	brows = { up = { BrowsUpDownL = -0.9, BrowsUpDownR = -0.9 } }, -- у модели плюс опускает брови
	eyes = { bones = { "Eye_L", "Eye_R" }, ref = "body" },
} )
