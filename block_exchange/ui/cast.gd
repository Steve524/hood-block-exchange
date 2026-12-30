extends RefCounted
## Everybody who appears in a call or a cutscene, dressed from the game's wardrobe.

const VISUAL := "res://scripts/characters/character_visual.gd"
const WARDROBE := "res://scripts/props/clothing_catalog.gd"
const BODY := "res://assets/Characters/Customizable/Base_Custom_Character.glb"
const BODY_FEMALE := "res://assets/Characters/Customizable/Base_Custom_Character_Female.glb"
const READY_MADE := "res://assets/Characters/%s.glb"

## Call id -> who is on the line.
const CALLERS := {
	"ceo_boomerang": "lex", "job_interview_heist": "len", "scooter_squeeze": "wes",
	"bike_lock_quantum": "sal", "napkin_plan": "dot", "ram_grillz": "slim",
	"rooftop_rocket": "rita", "flavor_futures": "dash", "miracle_soup": "evie",
	"diss_insider": "duke", "sell_low_buy_high": "copy", "one_cone": "curb",
	"fry_oil_jam": "tuck", "operating_normally": "patty", "jar_audit": "dottie",
	"river_brain": "kev", "breaker_box": "zeke", "sock_portal": "pearl",
	"ghost_kitchen_ghost": "frankie", "pigeon_ceo": "bev",
}

## `wear`: item ids. `f`: female body. The rest goes to the game's look settings.
const LOOKS := {
	"lex": {"wear": "suit_jacket_navy,suit_pants_navy,dress_shoes_black", "hair": "3a2a1c"},
	"len": {"wear": "hawaiian_shirt,cargo_shorts_camo,sun_visor,sneakers_white", "hair": "b0a48c"},
	"wes": {"wear": "track_jacket_red,track_pants_red,headband,sneakers_red", "skin": 0.3, "hair": "14100e"},
	"sal": {"wear": "long_sleeve_white,trousers_white,chef_hat,boots_black", "hair": "2a1c14"},
	"dot": {"f": true, "wear": "suit_jacket_grey_plaid,suit_pants_grey_plaid,fedora,dress_shoes_black", "hair": "6a3020"},
	"slim": {"wear": "fur_coat_leopard,jeans_black,leopard_pimp_hat,gold_gloves,sunglasses,dress_shoes_tan", "skin": 0.6, "hair": "100c0a"},
	"rita": {"f": true, "wear": "puffer_vest,jeans_dark,hard_hat,boots_suede", "hair": "8a4a24"},
	"dash": {"wear": "tee_tie_dye,sweatpants_grey,propeller_beanie,sneakers_red", "hair": "c89040", "eye_size": 1.0},
	"evie": {"f": true, "wear": "sweater_cable,corduroy_brown,bandana,oven_mitts,boots_suede", "skin": 0.6, "hair": "201814"},
	"duke": {"wear": "bomber_jacket,jeans_black,baseball_cap,sunglasses,sneakers_white", "skin": 0.6, "hair": "100c0a"},
	"copy": {"f": true, "wear": "suit_jacket_brown,suit_pants_brown,visor_green,dress_shoes_brown", "hair": "9a9488"},
	"curb": {"wear": "puffer_vest,khakis,traffic_cone,boots_black", "hair": "5a4a3a"},
	"tuck": {"wear": "flannel_red,jeans_dark,cowboy_hat,boots_suede", "skin": 0.3, "hair": "1c1410"},
	"patty": {"f": true, "wear": "denim_jacket,jeans_black,tinfoil_hat,sneakers_black", "hair": "c05a28"},
	"dottie": {"f": true, "wear": "puffer_jacket,khakis,police_hat,boots_black", "hair": "c8c2b6"},
	"kev": {"wear": "turtleneck,trousers_white,pirate_hat,boots_black", "hair": "d8d0c0"},
	"zeke": {"wear": "hoodie,sweatpants_grey,beanie,sneakers_black", "skin": -0.4, "hair": "20201e"},
	"pearl": {"f": true, "wear": "sweater_nordic,corduroy_brown,beanie_pompom,sneakers_white", "hair": "dcd8d0"},
	"frankie": {"wear": "tee_rooster,jeans_light,chef_hat,sneakers_black", "hair": "80401c"},
	"bev": {"f": true, "wear": "trench_coat,chinos_olive,bucket_hat,boots_suede", "hair": "b8b2a8"},

	"vest": {"wear": "long_sleeve_white,khakis,dress_shoes_tan,sunglasses", "hair": "b08850"},
	"vest2": {"wear": "suit_jacket_tan_plaid,suit_pants_tan_plaid,dress_shoes_tan", "hair": "302018"},
	"vest3": {"wear": "suit_jacket_black,suit_pants_black,dress_shoes_black", "hair": "181410", "skin": 0.3},
	"suit": {"wear": "suit_jacket_black,suit_pants_black,dress_shoes_black", "hair": "44382c"},
	"suit2": {"wear": "suit_jacket_brown,suit_pants_brown,dress_shoes_brown", "hair": "888078"},
	"suit3": {"f": true, "wear": "suit_jacket_navy,suit_pants_navy,dress_shoes_black", "hair": "1c1612", "skin": 0.3},
	"mask": {"wear": "suit_jacket_black,suit_pants_black,robber_mask,leather_gloves,dress_shoes_black"},
	"skipper": {"wear": "fur_coat_leopard,sweatpants_grey,bandana,sunglasses", "hair": "c0b8a8"},
	"auditor": {"wear": "suit_jacket_grey_plaid,suit_pants_grey_plaid,visor_green,dress_shoes_black", "hair": "a09890"},
	"lab": {"wear": "long_sleeve_white,trousers_white,nitrile_gloves,sneakers_white", "hair": "6a5a48"},
	"priest": {"wear": "suit_jacket_black,suit_pants_black,turtleneck,dress_shoes_black", "hair": "d0c8bc"},
	"ghost": {"wear": "long_sleeve_white,trousers_white,chef_hat", "ghost": true},
	"kid": {"wear": "hoodie,jeans_light,sneakers_white", "hair": "3a2418", "small": 0.82},
	"child": {"wear": "tee_tiger,jean_shorts_light,party_hat,sneakers_red", "hair": "8a5a2c", "small": 0.62},
	"soundguy": {"wear": "tee_skull,jeans_black,beanie,sneakers_black", "hair": "4a3020"},
	"soundfur": {"wear": "fur_coat_leopard,jeans_black,beanie,sunglasses,sneakers_black", "hair": "4a3020"},
	"reporter": {"wear": "trench_coat,suit_pants_brown,fedora,dress_shoes_brown", "hair": "3a2a20"},
	"reporter2": {"f": true, "wear": "trench_coat,jeans_dark,beret,boots_black", "hair": "5a2c1a"},
	"teller": {"f": true, "wear": "long_sleeve_white,suit_pants_black,dress_shoes_black", "hair": "2c1c14"},
	"cop": {"model": "Cop_Base"},
	"c1": {"model": "CyanShirtGuy"},
	"c2": {"model": "AsianGirl"},
	"c3": {"model": "YellowShirtGuy"},
	"c4": {"model": "GothGirl"},
	"c5": {"model": "JackedGuy"},
	"c6": {"model": "AsianWhiteGirl"},
	"c7": {"model": "AfricanHappyGuy"},
	"c8": {"model": "TomBoyGirl"},
	"c9": {"model": "WhiteGuyTwo"},
}


## A dressed character, not in the tree yet. Null outside the game. Call dress()
## once it is in the tree.
static func build(who: String) -> Node3D:
	if not LOOKS.has(who) or not ResourceLoader.exists(VISUAL):
		return null
	var look: Dictionary = LOOKS[who]
	var path := BODY_FEMALE if look.get("f", false) else BODY
	if look.has("model"):
		path = READY_MADE % look.model
	if not ResourceLoader.exists(path):
		return null
	var body: Node3D = load(VISUAL).new()
	body.set_model_path(path)
	return body


static func dress(body: Node3D, who: String) -> void:
	var look: Dictionary = LOOKS[who]
	if not look.has("model"):
		var settings := {"body": "female" if look.get("f", false) else "male"}
		for key: String in ["skin", "hair", "eye_size"]:
			if look.has(key):
				settings[key] = look[key]
		body.set_look(settings)
		var pieces := PackedStringArray()
		for id: String in String(look.wear).split(","):
			pieces.append("x:" + id)
		body.set_worn_pieces(load(WARDROBE).worn_pieces(",".join(pieces)))
	body.scale = Vector3.ONE * float(look.get("small", 1.0))
	if look.get("ghost", false):
		haunt(body)


static func haunt(body: Node3D) -> void:
	var mist := StandardMaterial3D.new()
	mist.albedo_color = Color(0.62, 0.9, 1.0, 0.42)
	mist.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist.emission_enabled = true
	mist.emission = Color(0.3, 0.6, 0.75)
	mist.emission_energy_multiplier = 0.7
	for part in body.find_children("*", "MeshInstance3D", true, false):
		part.material_override = mist
