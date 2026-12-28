extends Node
## Story mode ("I'm goin' fishin'"): the goals, rumors, tips and finds the journal keeps,
## the opening, and the story's own lines. Free Fish skips all of it.
##
## Booker writes every line with a voice. His lines are in LINES word for word; the
## rest are "[Booker: ...]" placeholders saying what the line has to do. Short labels
## (goal names, button words) are drafts he can change.
##
## Goals open and close as the player does things: main.gd and the shop call the on_*
## hooks, and poll() (twice a second) checks what can be seen in the world.

signal entry_added(tab: String, id: String)   # something new in the journal
signal changed
signal map_hint(pos: Vector2, label: String)
signal map_unhint(label: String)   # take a hint pin back off the map (by its label)
signal thought(text: String)   # a thought to show now (main.gd puts it on the HUD)   # pencil a rough mark on the paper map (tiles)

const TABS := ["Goals", "Rumors", "Tips", "Finds"]

## Booker's lines, word for word (plan doc, 2026-12-16).
const LINES := {
	"note": "Tomorrow. 9:00am. City Hall deeds. Plot #13426. This will cover it.",
	"paper": "The Default Times",
	"headlines": [
		"NORTH END NEIGHBORHOOD OUT IN CONTROVERSIAL DEAL",
		"DEMOLITION FOR SYNERGYCO DEAL NEARS COMPLETION",
		"LAWSUITS ABOUND FOR SYNERGY'S 'TECHNOLOGY CENTER'",
		"FORMER SYNERGY SITE PENDING SALE",
	],
	"clerk": "I mean...this doesn't seem right? But it's what it says on the paper. I don't get paid enough to care...",
	"dam": "I don't think that's supposed to be like that...",
	"bampy": "I think this is the biggest bass I'll ever catch. It's gotta be a state record. Why the hell is it named 'Bampy'?",
	"ending": "You still owe me $13.",
	"water": [
		["THE WATER IS...CLEARER?", "It still looks entirely like garbage."],
		["THE WATER IS CLEARER", "It no longer smells when you camp near the shore."],
		["THE WATER IS CLEARER", "No, it's not the tannins. It's still dirty as hell."],
		["THE WATER IS CLEARER!", "Is...is that blue? Oh, it's my sunglasses."],
		["THE WATER HAS CLEARED!", "Your own personal oasis."],
	],
}

## The shop's talk. All placeholders until Booker writes them.
const SHOP := {
	"keeper": "Shopkeeper",   # (speaker label)
	"you": "You",
	"first_hello": "Hey there. Been wonderin' when you'd show up. Nice to meet the new owner of Turner Pond. Name's Bruce.",
	"no_rod": "Coming out here with no rod? Unbelievable. You got any money? No? $7 isn't gonna cut it, pal.",
	"gift": "You know wait, wait a minute. I think I've got...yeah. Here, you can take this one. It was my granddaughter's.",
	"gift_after": "Don't worry, she's grown. You can keep it. Good luck out there.",
	"hello": "Hey there, how ya doin'?",
	"shop_ask": "So Bruce, What's the deal with this place? Didn't they clear out everything around here? How are you still running a bait shop on land I just bought?",
	"shop_reply": "I mean I could close up shop, if you like. Take it up with the turtle...",
	"water_ask": "Hey Bruce, why is the water so...uh...gross?",
	"water_reply": "Well, it's filled with mercury. And industrial runoff. And garbage. Years ago, the water used to run. Now the dam doesn't even flow anymore.",
	"axe_choice": "Ask about an axe",
	"axe_ask": "[Booker: you ask Bruce if he knows where you could get an axe, you're burning sticks]",
	"axe_reply": "[Booker: Bruce says somebody left one in a stump by the old fire ring out on the island, and you'd need a boat to get to it]",
	"boat_ask": "Bruce, any chance you've seen a boat around here anywhere?",
	"boat_reply": "I think I remember some kids dumped a canoe down back behind the swimmin' hole. Near the path to the point. Might smell a bit like coyote piss...",
	"bye": "Take it easy!",
	# Bampy, one story per rung of the ladder (the plan's "what the player learns")
	"bampy_ask": "Any news?",
	"bampy1": "You know, there is a story we all used to tell. Bampy. The king largemouth. No one's ever caught him...",
	"bampy2": "You know, when I was a kid, swimming out in the Swimmin' Hole, somethin' damn near swallowed my whole foot. Catfish don't get that big over here. And I had the bass rash for days...",
	"bampy3": "You found that old jeep in the woods? You know, there's another one around somewhere. Went through the ice back in the day. Probably still down there in the Swimmin' Hole...",
	"bampy4": "My nephew took that photo back in the 90s. Swears it's of Bampy himself. Only ever saw him at dawn or dusk...",
	"bampy5": "That Ol' Bamp, he's a discerning fella. Not gonna entice him without some big shiners. Unless you're really good with them lures...",
	"bampy6": "You know, I don't know how big that Ol' Bamp is, but he's broken off damn near everyone that's tried. You'll need the really high pound test...",
	"proof_show": "So about that whole...turtle thing. You know anything about this, Bruce?",
	"proof_reply": "I uh...no. What? No...I never even saw one of those turtles. I mean, I'm sure they're out there...I just...leave it alone, kid.",
	"sell_finds": "You know, my son knows a guy that would buy some of this junk...",
	"bampy_none": "Same old same old, you know?",
	"bampy_after": "Hot damn, you caught him! I wasn't sure he was even real!",
	# the trashed jon boat (Booker's lines, verbatim) -> the 'Gwam unlocks
	"jon_choice": "Ask about the trashed jon boat",
	"jon_ask": "I saw an old jon boat out there in the woods. Looked pretty ripped up.",
	"jon_reply": "*laughing* \"Oh yeah, that old thing. My nephews used to play with it in the woods, they called it the 'U.S.S. Boat.' We used to take it to The 'Gwam when I was a kid...\"",
	"jon_jammed": "[Booker: Bruce laughs about the old boat but won't get into it while the water's plugged up: somebody ought to clear the logs at the north bridge]",
	"unlocked": "Spot Unlocked:",
	# asked for a second big lead in one day (Story.lead_free)
	"lead_wait": "[Booker: Bruce has told you enough for one day, come back tomorrow]",
	# the old truck in the woods (truck goal): all placeholders
	"truck_choice": "Ask about a truck",
	"truck_ask": "You got any leads on a truck? Taking the bus all the time is a drag.",
	"truck_reply": "I had a truck out here once. An old Lyoto. That thing ran for years. Probably still out there on the dirt road. Would need uh...some serious fixin' up.",
	"truck_reply_seen": "I think you already saw my old truck out there. Best I can do. If you can find all the parts, my buddy Joe could take a look at it.",
	"joe_choice": "Ask Joe to fix the truck",
	"joe_ask": "Hey Bruce, you think you could call your guy Joe? I'm pretty sure we have all we need.",
	"joe_reply": "Yeah, I'll give him a call. He'll have it up and running tomorrow, he's good for it.",
	"joe_broke": "Look, this guy's my friend, but it's not a charity. Come back when you've got enough cash.",
	"joe_waiting": "Yeah he's still working on it, kid. Don't worry, he's not gonna stiff ya. It'll be ready soon.",
	# the boat trailer (trailer goal): all placeholders
	"trailer_choice": "Ask about a trailer",
	"trailer_ask": "Hey Bruce, I think it's time I upgrade my boat situation. You have any leads on a trailer for the truck?",
	"trailer_reply": "There's an old frame out back, I think... definitely needs tires. I can check the welds and shore it up for you. Oh, and a hitch. Needs a hitch!",
	"weld_choice": "Weld the trailer",
	"weld_ask": "Is this good enough for the trailer? The tires are...pretty bald.",
	"weld_reply": "Ahh it'll be fine. It's just the trailer. It's not like it's carrying anything expensive. I'll leave it out front in the morning.",
	"weld_broke": "I don't put on the welder's mask for free, kid. Come back.",
	"weld_waiting": "Jeez kid, I'm workin' on it. Not as fast as I used to be, you know?",
	# "Ask about the water" keeps up with the cleanup (Story.water_talk picks one).
	# The first ask/reply are water_ask/water_reply above.
	"water_ask_again": "How's the water looking today?",
	"water_again": "Like iodine colored crap, why do you ask?",
	"water_dam": "Seems a little less stagnant lately, I guess.",
	"water_barrel": "Stinks a bit less. Think the bait is coming back on the north side.",
	"water_both": "All things considered, pretty good. We need to do something about that mercury.",
	"water_tip": "They said 'grow pickerelweed?' We already got pickerelweed! Oh... the white one? Yeah, that might actually work, you know...",
	"water_treating": "Finally starting to clear up, looks like.",
	"water_clean": "I'll tell you what, I've never seen it this clean in my lifetime.",
	# Harry (the 'Gwam): once you've met him, Bruce and Harry swap stories about each other.
	"harry_choice": "Ask about Harry",
	"harry_ask": "Hey Bruce, you know Harry, over at Agawam?",
	"harry_more": "Ask about Harry again",
	"harry_done": "I think I've done enough proddin'. I forgot most of the good ones.",
}

## Harry's boat rentals at the 'Gwam (his shop is GLEN below).
const YARD := {
	"keeper": "Harry",   # (speaker label)
	"hello": "Hey there, you need a rental? Or some tackle?",
	"rent_jon": "Just be careful with the motor. She PROBABLY won't flood...",
	"rent_canoe": "Alright. Hope your arms are strong!",
	"rented": "You can't just rent out all my boats, other people come here to fish, you know!",
	"broke": "Sorry, that's not enough, man.",
	"bye": "Have a good one!",
}
const RENT_PRICE := {&"jon": 18, &"canoe": 10}
## Buying the jon boat outright, and the environmental police's tickets: Harry's lines
## (a ticket at his lake: he won't rent to you, and you can't use the ramp, till it's paid).
const TOW := {
	"buy_choice": "Buy a jon boat",
	"buy": "Great, you want someone to put that on your trailer for you? Maybe I can throw somebody in the parking lot a fiver...",
	"buy_broke": "What's wrong, you broke? Come on now.",
	"buy_trailer": "If you bring the trailer here, I'll get the boat on it. What are you gonna do without the trailer, drag it with a rope?",
	"fine_choice": "Pay the parking ticket",
	"fine_paid": "Alright, watch yourself kid. They don't take kindly to repeat offenders, and I don't need them hanging around here all the time...",
	"fine_broke": "The E-Po's don't accept old fishing line as payment, you know.",
	"fine_block": "You still owe them on your ramp ticket, I can't rent you a boat. They'll be all over my ass!",
}
const JON_PRICE := 220
## The used bass boat on a trailer by Harry's shop, once the herring run's back: looking at it
## and asking opens up Long Pond. Harry takes your jon boat in trade. One boat of your own at a
## time: `hull` says which. Its prop hits rocks (Boat.struck): bent, then sheared off.
const BASS_PRICE := 650
const BASS_TRADE := 120
const BASS_AT := Vector2(12.1, 229.0)     # the trailer's axle (tiles), and the way it points
const BASS_YAW := -PI / 2.0
const PROP_PRICE := 45
const BASS := {
	"buy_choice": "Buy the bass boat",
	"buy": "[Booker: Harry sells you the bass boat; he keeps your jon boat in trade if you had one]",
	"buy_broke": "[Booker: Harry, you can't afford the bass boat yet]",
	"buy_trailer": "[Booker: Harry, bring your trailer here hitched to the truck (with your jon boat on it, if you've got one)]",
	"prop_choice": "Fix the prop",
	"prop": "[Booker: Harry puts a new prop on, and a word about rocks]",
	"prop_broke": "[Booker: Harry, that's not enough for a prop]",
	"prop_bring": "[Booker: Harry, bring the boat here and he'll fix the prop]",
}
## Glen Charlie Baits, the 'Gwam's one shop, in the boathouse by the highway (Booker
## 2026-12-20: one shop, there). Harry runs all of it: bait, food, coffee, the pup tent and
## the boat rentals (his rental lines are in YARD above).
const GLEN := {
	"shop": "Glen Charlie Baits",
	"keeper": "Harry",
	"you": "You",
	"hello": "Hey there, you need a rental? Or some tackle?",
	"pup_rent": "Alright, you get one night with the tent, then we need it back.",
	"pup_have": "You already got a tent today. Don't tell me you lost it...",
	"broke": "Sorry, that's not enough, man.",
	"bye": "Have a good one!",
	# the Bruce/Harry story swap (story mode; opens after Bruce's first Harry story)
	"bruce_choice": "Ask about Bruce",
	"bruce_ask": "Bruce told me a story about you...",
	"bruce_more": "Tell Harry what Bruce said",
	"bruce_done": "If I tell you any more stories about Ol' Bruce, you'll have to get a lawyer.",
	# the herring run (the 'Gwam's quest): you've seen the choked ladder, then ask Harry
	"ladder_choice": "Ask about the fish ladder",
	"ladder_ask": "Hey Harry, what's up with the fish ladder? It's all clogged up?",
	"ladder_reply": "Boy, do I remember that herring run. Someone used to maintain it. Now, State says it belongs to the City. City says it belongs to the State. My old back says it's someone else's problem...",
	"ladder_open": "Oh yeah...looks like someone's been poking at it. Still not clear though.",
	"ladder_thanks": "Well well... someone took care of that fish ladder, I see? Maybe the damn herring can make it up there now.",
	# the Grindle, once the ladder runs (one rung at a time, like Bruce's Bampy ladder)
	"news_choice": "Any news?",
	"grindle1": "You know, back in the day, when the herring run was huge, people used to talk about something nasty, snapping them all up at the ladder. The Grindle. Some kind of eel thing. Crazy stuff.",
	"grindle2": "Hey kid, I asked around, and the old timers told me that they used to watch that thing thrash its way up Maple Springs, chasing up schools of herring. But uh...most of those guys have caught one too many, if you know what I mean?",
	# Long Pond, once the herring run's back
	"lp_choice": "Ask about the bass boat",
	"lp_ask": "[Booker: you ask Harry about the used bass boat out front]",
	"lp_reply": "[Booker: Harry says she's too much boat for the 'Gwam, she belongs on Long Pond in Lakeville; his brother Ralph runs the shop by the ramp; watch out for the rocks]",
	"grindle3": "So... yup. Probably a huge as heck bowfin. They like it still, just when it gets dark.",
}

## Long Pond's shop: Ralph, Harry's brother. Same counter as Harry's (ShopMenu._glen_choices),
## his own words. Whatever isn't here falls back to GLEN, YARD and TOW.
const RALPH := {
	"shop": "Ralph's Bait",
	"keeper": "Ralph",
	"hello": "[Booker: Ralph, Harry's brother, says hello]",
	"pup_rent": "[Booker: Ralph rents you a pup tent for the night]",
	"pup_have": "[Booker: Ralph, you already rented a tent today]",
	"broke": "[Booker: Ralph, that's not enough money]",
	"bye": "[Booker: Ralph says goodbye]",
	"rent_jon": "[Booker: Ralph rents you a jon boat; watch out for the rocks]",
	"rent_canoe": "[Booker: Ralph rents you a canoe]",
	"rented": "[Booker: Ralph, you've already got that boat out today]",
	"buy": "[Booker: Ralph sells you a jon boat and loads it on your trailer]",
	"buy_broke": "[Booker: Ralph, you can't afford the jon boat yet]",
	"buy_trailer": "[Booker: Ralph, bring your trailer here (hitched to the truck) and he'll load the boat on it]",
	"fine_paid": "[Booker: Ralph takes the money for your parking ticket]",
	"fine_broke": "[Booker: Ralph, that's not enough to cover the ticket]",
	"prop": "[Booker: Ralph puts a new prop on, and a word about the rocks out there]",
	"prop_broke": "[Booker: Ralph, that's not enough for a prop]",
	"prop_bring": "[Booker: Ralph, bring the boat here and he'll fix the prop]",
	"fine_block": "[Booker: Ralph won't rent you a boat until your parking ticket is paid]",
	# the survey (Long Pond's quest): once you've hit a rock or seen the clams, ask him
	"survey_choice": "Ask about the rocks and the clams",
	"survey_ask": "[Booker: you tell Ralph about the rocks nobody marked, or the little clams all over the shallows]",
	"survey_reply": "[Booker: Ralph says the environmental police want the rocks marked and the invasive clams mapped, and they'd pay whoever does it]",
	"survey_ticket": "[Booker: Ralph adds that they'll forget about your parking ticket if you take the job]",
	"survey_more": "Ask where to look next",
	"survey_hint": "[Booker: Ralph remembers a spot you haven't checked yet and marks it on your map]",
	"survey_wait": "[Booker: Ralph can't think of anywhere else today, ask him tomorrow]",
	"survey_acre": "[Booker: Ralph on Acre Rock: a quarter mile north of Hemlock Point, just under the surface, nobody ever sees it until they hit it]",
	"survey_show": "Show Ralph the chart",
	"survey_done": "[Booker: Ralph looks over your finished chart, pays you from the environmental police, and says the fishing around those rocks will be easier now]",
	# One Eyed Milton, once the chart's done (one rung at a time)
	"news_choice": "Any news?",
	"milton1": "[Booker: Ralph tells you about One Eyed Milton: the last guy to catch him was from Milton, he'd eye-hooked the fish, and it bit off his finger before flopping back in the water]",
	# Onota, once the chart's done: the mounted pike on his wall
	"pike_choice": "Ask about the mounted pike",
	"pike_ask": "[Booker: you ask Ralph about the big mounted pike that wasn't on his wall before]",
	"pike_reply": "[Booker: Ralph says it came from Onota Lake out in Pittsfield, where Wayne has a shop and a lakehouse; there's nothing like a pike around here, it's a long way out the Mass Pike]",
	"milton2": "[Booker: you caught a pickerel here; Ralph says Milton lives way up the Snake River marsh and only hunts early in the morning]",
}

## Onota's shop: Wayne, by the ramp in Burbank Park. Same counter again, his own words.
const WAYNE := {
	"shop": "Wayne's Bait",
	"keeper": "Wayne",
	"hello": "[Booker: Wayne says hello, happy-go-lucky, a little too friendly]",
	"pup_rent": "[Booker: Wayne rents you a pup tent for the night]",
	"pup_have": "[Booker: Wayne, you already rented a tent today]",
	"broke": "[Booker: Wayne, that's not enough money]",
	"bye": "[Booker: Wayne says goodbye]",
	"rent_jon": "[Booker: Wayne rents you a jon boat; the north end is choked with weeds]",
	"rent_canoe": "[Booker: Wayne rents you a canoe]",
	"rented": "[Booker: Wayne, you've already got that boat out today]",
	"buy": "[Booker: Wayne sells you a jon boat and loads it on your trailer]",
	"buy_broke": "[Booker: Wayne, you can't afford the jon boat yet]",
	"buy_trailer": "[Booker: Wayne, bring your trailer here (hitched to the truck) and he'll load the boat on it]",
	"fine_paid": "[Booker: Wayne takes the money for your parking ticket]",
	"fine_broke": "[Booker: Wayne, that's not enough to cover the ticket]",
	"fine_block": "[Booker: Wayne won't rent you a boat until your parking ticket is paid]",
	"prop": "[Booker: Wayne puts a new prop on]",
	"prop_broke": "[Booker: Wayne, that's not enough for a prop]",
	"prop_bring": "[Booker: Wayne, bring the boat here and he'll fix the prop]",
	# the drawdown (Onota's quest): you've seen the old road run into the water, then ask him
	"road_choice": "Ask about the old road",
	"road_ask": "[Booker: you tell Wayne you found a road that runs straight into the lake]",
	"road_reply": "[Booker: Wayne says the road crossed the valley before the 1865 dam raised the lake 8 feet; the city still lets the lake down a few feet to knock back the weeds, but the dam's gate has been stuck, and you're welcome to try it]",
	"road_open": "[Booker: Wayne reminds you: the gate's at the dam, up in the northeast cove; the lake takes a night to drop and only stays down a few days]",
	"road_show": "Tell Wayne you walked it",
	"road_done": "[Booker: Wayne can't believe you walked the old road; he tells you to use his lakehouse on the west shore whenever you like, bed and dock]",
	# the big pike, once the lake's back up
	"pike1": "[Booker: Wayne says with the weeds knocked back people are seeing a huge pike up north; he's fought it once himself]",
	"pike2": "[Booker: Wayne says it sits in the 25 foot hole by Thomas Island and hunts in the morning; you'll need a heavy leader]",
}

## The story swap, in order: Bruce tells one about Harry, then Harry tells one back
## about Bruce, and so on. Each line is [who, line]. Bruce's go in his shop's talk, Harry's
## in Glen Charlie Baits'. All placeholders (sheet rows "Bruce & Harry").
const HARRY_SWAP := [
	["bruce", "Oh yeah, Harry and I go way back. Been best friends since we were kids. Ask him about what happened with the owl..."],
	["harry", "What the? Oh, yeah, we snuck out back to Copicut, before you could fish there. Drove a jeep right up on the beach. I cast out, and this owl swoops down and just, grabbed my bait. Had to cut the line. Ask him about the time he was the biggest fish..."],
	["bruce", "Oh that one, huh? We were out fishin' with my son, and the little bastard whips back to cast and sets a treble hook into my arm. It was still early, so I had Harry cut it out with my pocketknife and we went back to fishing. He was puking over the side..."],
	["harry", "I was seasick that day! He's a crazy bastard, that one. If we're talking saltwater, ask him about that time he almost sunk his son and my brother."],
	["bruce", "He went there, didn't he? Look, I put the plug in the bait tank instead of the bilge, it's an honest mistake. We were only 10 minutes out when we had to go back and beach. No big deal. Ask him why we stopped going saltwater fishing."],
	["harry", "Ask me why? That crazy son of a gun almost sunk us in Quicks Hole!"],
]

## Story spots: the first time you walk near one, a small italic thought.
const THOUGHTS := {
	"dam": "dam",   # -> LINES.dam
}

## Goals, in the order the journal lists them. Labels are drafts; bodies are Booker's.
const GOALS := {
	"bait_shop": {"label": "Visit Bruce's Baits", "body": "You can't fish without a rod! No, you can't make one out of sticks, this isn't that kind of game. Mostly. Gotta find the BAIT SHOP."},
	"first_fish": {"label": "Catch a fish", "body": "Got one. Could probably sell this back to Bruce. Or keep it. Fish from here probably won't be too filling just yet..."},
	"camp": {"label": "Make camp", "body": "Need to find a place to get settled. I'll look for somewhere nice.",
		"steps": [["tent", "Pitch the tent"], ["fire", "Light a fire"]]},
	"boat": {"label": "Ask about a boat", "body": "[Booker: journal note: the bigger bass sit just past where you can cast from shore, you need a boat, Bruce might know of one]"},
	"axe": {"label": "Find the axe", "body": "Getting sick of making a fire out of piles of sticks. I wonder if there's an axe out here somewhere?",
		"steps": [["ask", "Ask Bruce about an axe"], ["take", "Take the axe from the island"]]},
	"ask_water": {"label": "Ask about the water", "body": "I don't think I've ever seen a lake this...red before. I should ask why this place is so disgusting."},
	"dam": {"label": "Why is the dam dry?", "body": "Bruce says the pond used to have moving water. I wonder what happened to the dam?",
		"steps": [["look", "Look at the dam"], ["tree", "Chop the fallen tree"], ["junk", "Haul out the junk"], ["log", "Pry out the wedged log"]]},
	"canoe": {"label": "Find the canoe", "body": "Apparently there is a canoe somewhere just south of the \"Swimming Hole\", whatever that is. Hopefully he's wrong about the coyote piss..."},
	"truck": {"label": "Fix up the old truck", "body": "I should ask Bruce about getting a truck out here. The bus isn't going to cut it.",
		"steps": [["find", "Find the truck"], ["parts", "Gather the parts"], ["joe", "Have Joe fix it"]]},
	"gwam": {"label": "Get to the 'Gwam", "body": "Bruce mentioned he used to fish at \"The 'Gwam.\" There's a bus stop at the four corners where I could grab a ride.",
		"steps": [["bus", "Take the bus"], ["fish", "Catch a fish at the 'Gwam"]]},
	"trailer": {"label": "Get a boat trailer", "body": "I've got a truck and a good chunk of cash. I should buy a boat! Sound logic. I'll just need to find something to haul it with. I'll ask Bruce.",
		"steps": [["parts", "Find the tires and a hitch"], ["weld", "Have Bruce weld it"], ["boat", "Buy a jon boat from Harry"], ["launch", "Back it down the ramp"]]},
	"longpond": {"label": "Get to Long Pond", "body": "[Booker: journal entry: Harry told you about Long Pond in Lakeville, big water with rocks that eat props; it's up Route 18]",
		"steps": [["go", "Ride or drive there"], ["launch", "Get a boat on the water"], ["fish", "Catch a fish at Long Pond"]]},
	"bassboat": {"label": "Buy the bass boat", "body": "[Booker: journal entry: there's a used bass boat for sale out front of Harry's]",
		"steps": [["ask", "Ask Harry about it"], ["buy", "Buy it"], ["launch", "Launch it"]]},
	"onota": {"label": "Get to Onota Lake", "body": "[Booker: journal entry: Ralph told you about the pike in Onota Lake, way out in Pittsfield; Wayne runs the shop there]",
		"steps": [["go", "Ride or drive there"], ["launch", "Get a boat on the water"], ["fish", "Catch a fish at Onota"]]},
	"survey": {"label": "Chart Long Pond", "body": "[Booker: journal entry: the environmental police want the rocks marked and the invasive clam beds mapped; Ralph's collecting it]",
		"steps": [["rocks", "Mark the rocks (from a boat, going slow)"], ["clams", "Map the clam beds (wade in, needs waders)"], ["ralph", "Show Ralph the chart"]]},
	"shells": {"label": "Spread some shells", "body": "[Booker: journal entry: try the Long Pond local's idea, haul empty clam shells home and spread them where the bad water came in]",
		"steps": [["dig", "Fill 4 pails at Long Pond's clam beds"], ["spread", "Spread them along Turner's northeast shore"], ["settle", "Give them time to work"]]},
	"hoax": {"label": "Was it a hoax?", "body": "There was some kind of rare box turtle found out here. Is that why they stopped development? Then why did they sell it to me?",
		"steps": [["sign", "Read the research sign"], ["proof", "Find where it was staged"], ["bruce", "Show Bruce"]]},
	"drawdown": {"label": "Let the lake down", "body": "[Booker: journal entry: an old road runs under Onota from before the dam; Wayne says if somebody frees the stuck gate the lake would drop enough to walk it]",
		"steps": [["rack", "Clear the gate's rack at the dam"], ["wheel", "Free the gate wheel (pry bar)"], ["open", "Open the gate"], ["road", "Walk the old road once the lake drops"], ["wayne", "Tell Wayne"]]},
	"herring": {"label": "Fix the fish ladder", "body": "I wonder if I could clear that fish ladder. If the herring run comes back, these bass will grow huge...",
		"steps": [["junk", "Clear out the pools"], ["board", "Replace the broken baffle"], ["grate", "Clear the tunnel grate"]]},
	"plants": {"label": "Grow some plants", "body": "Someone at Agawam suggested planting some pickerelweed in Turner to help with the chemicals. I might be able to dig some up here. The white ones.",
		"steps": [["dig", "Dig 4 white pickerelweed (shovel)"], ["plant", "Plant them in the West pond"], ["root", "Wait 5 days for roots"]]},
	"barrel": {"label": "Get rid of the barrel", "body": "There's a pretty big barrel leaking...something up on the northeast part of the pond. Probably Synergy...",
		"steps": [["dig", "Dig it out (shovel)"], ["wrap", "Contain it (spill kit)"], ["move", "Cart it to the bait shop lot"], ["pickup", "Hazmat pickup (every 7th day)"]]},
}
const GOAL_ORDER := ["bait_shop", "first_fish", "boat", "camp", "axe", "ask_water", "dam", "canoe", "barrel", "hoax", "gwam", "plants", "herring", "truck", "trailer", "bassboat", "longpond", "survey", "shells", "onota", "drawdown"]

const RUMORS := {
	"envelope": {"label": "Who sent the envelope?", "body": "Someone sent me 20 bucks and a note, and now I own a pond. What the hell?"},
	"canoe": {"label": "A canoe in the woods?", "body": "Bruce mentioned something about an old canoe behind the Swimmin' Hole."},
	"bampy1": {"label": "The old bass", "body": "Apparently there's a giant largemouth named \"Bampy\" somewhere in this pond. I'll keep an eye out."},
	"bampy2": {"label": "Not the pond", "body": "Bruce told me I should search for Bampy in the Swimmin' Hole."},
	"bampy3": {"label": "The Jeep", "body": "I don't know where all these jeeps are coming from, but another one is under the water somewhere."},
	"bampy4": {"label": "His hours", "body": "Bruce showed me an old photo, apparently taken at dawn or dusk. He claims it's Bampy."},
	"bampy5": {"label": "His dinner", "body": "I'll need shiners or a good lure to convince Bampy to bite."},
	"bampy6": {"label": "Snapped lines", "body": "I'll need really heavy line if I want to catch that huge bass..."},
	"grindle1": {"label": "The Grindle", "body": "Harry told me about \"The Grindle?\" Some kind of monster eel fish? Maybe it's a bowfin..."},
	"grindle2": {"label": "Up the brook", "body": "The Grindle thing might be following herring up Maple Springs Brook."},
	"grindle3": {"label": "Still evenings", "body": "The Grindle might bite on a calm night at sundown."},
	"milton1": {"label": "One Eyed Milton", "body": "[Booker: journal: Ralph's story of One Eyed Milton, the giant pickerel that took a guy's finger]"},
	"milton2": {"label": "Up the Snake River", "body": "[Booker: journal: Milton lives up the Snake River marsh and hunts early in the morning]"},
	"pike1": {"label": "The big pike", "body": "[Booker: journal: Wayne's story of the huge pike in Onota's north end]"},
	"pike2": {"label": "By the island", "body": "[Booker: journal: the pike sits in the deep hole by Thomas Island and hunts in the morning; bring a heavy leader]"},
}
const BAMPY_RUNGS := ["bampy1", "bampy2", "bampy3", "bampy4", "bampy5", "bampy6"]

const TIPS := {
	"gwam_water": {"label": "A local's idea", "body": "Somebody fishing at Agawam suggested I try to grow some plants in the pond. Some white pickerelweed? Most of it is purple. It might help to clear up the water."},
	"lp_shells": {"label": "Another local's idea", "body": "[Booker: journal: a guy fishing Long Pond says all those empty clam shells would sweeten the bad water at Turner]"},
}

## Other anglers (OtherAnglers, AnglerTalk), by kind. Booker writes them all.
const ANGLERS := {
	"friendly": {
		"hello": "Hey there, how's it going?",
		"chat": "Pretty good. A few nice bass.",
		"secret": ["Green is the color!", "Red is the color!", "Can't go wrong with a plastic worm.", "I'd be using shiners if they weren't so damn expensive.", "I don't know, might try some mumpers."],   # one picked at random
		"tip": "Ahh you're the one that bought Turner? I've fished there before. The bottom's all muck. If you got some plants growing in there, I bet it would help. There's a patch of pickerelweed up north. The white one. Maybe try that?",
		"tip_shells": "[Booker: a local at Long Pond says to haul some of these empty clam shells home and spread them where Turner's bad water comes in]",
		"bye": "Good luck!",
	},
	"passive": {
		"hello": "Hey.",
		"chat": "Not bad. You?",
		"mad": "Hey, come on. I was here first!",
		"shout": "[Booker: a passive angler answers your angry gesture]",
		"bye": "Later.",
	},
	"hostile": {
		"hello": "What?",
		"chat": "Wouldn't you like to know?",
		"mad": "Hey get outta here! It's my spot!",
		"shout": "[Booker: shouting back when you wave them off, not leaving yet]",
		"gloat": "[Booker: they just landed a fish out of the spot they took from you]",
		"back_down": "[Booker: giving up and leaving after you waved them off]",
		"outfished": "[Booker: giving up because you landed a fish right in front of them]",
		"bye": "Finally.",
	},
}

const FINDS := {
	"note": {"label": "The envelope note", "body": LINES.note},
	"jeep": {"label": "A rusted Jeep", "body": "There's an entire jeep out here in the woods. I wonder the story behind it..."},
	"bampy": {"label": "Bampy", "body": LINES.bampy},
	"eviction": {"label": "Eviction notice", "body": "\"90 Day Notice to Vacate\" Well, at least they had some time..."},
	"photos": {"label": "Old photos", "body": "Found what looks like old family photos. It's a shame they cleared everyone out of here."},
	"antique_lure": {"label": "Antique lure", "body": "Found an old lure in a cellar. Looks like someone carved it. Maybe it'll catch a lunker."},
	"papers": {"label": "Filing box papers", "body": "Man, the City really screwed people on this deal. I'm surprised so many people took it. Synergy must have paid them off well."},
	"hubcap": {"label": "Old hubcap", "body": "Found a hubcap someone tossed into the woods. Somehow, I can tell it was in frustration..."},
	"grindle": {"label": "The Grindle", "body": "Yup, definitely a bowfin. A huge one. Still don't know what the \"Grindle\" means."},
	"milton": {"label": "One Eyed Milton", "body": "[Booker: journal: you finally caught One Eyed Milton, and you've still got all your fingers]"},
	"pike": {"label": "The big pike", "body": "[Booker: journal: you caught Onota's giant pike]"},
	"ox_shoe": {"label": "Ox shoe", "body": "[Booker: journal: an old ox shoe from the drowned road at Onota]"},
	"ice_saw": {"label": "Ice saw", "body": "[Booker: journal: a rusted ice saw off the lakebed, from when they cut the lake's ice to sell]"},
	"hoax_proof": {"label": "Hoax proof", "body": "I found a bunch of reference photos and painting supplies. They were...painting regular box turtles. I can't believe that worked."},
}

## Things to look at, search or pick up around the pond (map tiles). kind: "read",
## "search" or "pickup"; find: what goes in the Finds tab; sell: an old plate or bottle
## for Bruce; once: gone after you take it.
const LOOKS := {
	"eviction0": {"pos": Vector2(79.45, 149.7), "kind": "read", "find": "eviction", "think": "eviction"},
	"eviction1": {"pos": Vector2(91.05, 160.75), "kind": "read", "find": "eviction", "think": "eviction"},
	"eviction2": {"pos": Vector2(135.8, 166.3), "kind": "read", "find": "eviction", "think": "eviction"},
	"eviction3": {"pos": Vector2(79.45, 144.65), "kind": "read", "find": "eviction", "think": "eviction"},
	"eviction4": {"pos": Vector2(102.0, 191.6), "kind": "read", "find": "eviction", "think": "eviction"},
	# whose homes these were (Booker 2026-12-21): "home" is Kyle's, mailbox_2 is Bruce's
	"mailbox_home": {"pos": Vector2(82.4, 152.6), "kind": "read", "think": "mailbox_home"},
	"mailbox_2": {"pos": Vector2(90.4, 162.6), "kind": "read", "think": "mailbox_2"},
	"mailbox_johnson": {"pos": Vector2(98.8, 194.7), "kind": "read", "think": "mailbox_johnson"},
	"photos": {"pos": Vector2(78.2, 152.2), "kind": "search", "find": "photos", "once": true},
	"antique_lure": {"pos": Vector2(90.9, 165.0), "kind": "search", "find": "antique_lure", "once": true},
	"filing_box": {"pos": Vector2(132.5, 168.3), "kind": "search", "find": "papers", "once": true},
	"research_sign": {"pos": Vector2(153.4, 81.2), "kind": "read", "think": "research_sign"},
	"hoax_proof": {"pos": Vector2(163.9, 97.7), "kind": "search", "find": "hoax_proof", "once": true},
	"plate0": {"pos": Vector2(132.9, 166.6), "kind": "pickup", "sell": "plate", "once": true},
	"plate1": {"pos": Vector2(79.8, 150.6), "kind": "pickup", "sell": "plate", "once": true},
	"plate2": {"pos": Vector2(164.6, 96.6), "kind": "pickup", "sell": "plate", "once": true},
	"bottle0": {"pos": Vector2(83.4, 163.6), "kind": "pickup", "sell": "bottle", "once": true},
	"bottle1": {"pos": Vector2(91.6, 165.8), "kind": "pickup", "sell": "bottle", "once": true},
	"bottle2": {"pos": Vector2(130.6, 168.4), "kind": "pickup", "sell": "bottle", "once": true},
	"bottle3": {"pos": Vector2(96.9, 121.3), "kind": "pickup", "sell": "bottle", "once": true},
	"jon_boat": {"pos": Vector2(101.5, 178.5), "kind": "inspect", "think": "jon_boat", "flag": "saw_jon_boat"},
	"bass_boat": {"map": GWAM, "pos": BASS_AT, "kind": "inspect", "think": "bass_boat", "flag": "saw_bass_boat"},
	# on Onota's bare lakebed while it's let down (lure: one for your tackle box)
	"ox_shoe": {"map": ONOTA, "pos": Vector2(126.6, 114.6), "kind": "pickup", "find": "ox_shoe", "once": true},
	"ice_saw": {"map": ONOTA, "pos": Vector2(161.4, 116.7), "kind": "pickup", "find": "ice_saw", "once": true},
	"bed_lure0": {"map": ONOTA, "pos": Vector2(134.4, 117.4), "kind": "pickup", "lure": &"casting_spoon", "once": true},
	"bed_lure1": {"map": ONOTA, "pos": Vector2(150.6, 116.2), "kind": "pickup", "lure": &"bucktail_spinner", "once": true},
	"bed_lure2": {"map": ONOTA, "pos": Vector2(168.4, 117.6), "kind": "pickup", "lure": &"inline_spinner", "once": true},
	"bed_bottle0": {"map": ONOTA, "pos": Vector2(118.5, 113.6), "kind": "pickup", "sell": "bottle", "once": true},
	"bed_bottle1": {"map": ONOTA, "pos": Vector2(155.5, 117.7), "kind": "pickup", "sell": "bottle", "once": true},
	"bed_plate0": {"map": ONOTA, "pos": Vector2(131.4, 115.0), "kind": "pickup", "sell": "plate", "once": true},
}
const LOOK_REACH := 1.3
const LOOK_LABELS := {"read": "Read", "search": "Search", "pickup": "Pick up", "inspect": "Look"}
const LOOK_REACH_OF := {"jon_boat": 1.8, "bass_boat": 2.2}
## The Turner bus stop, for the map pin when the 'Gwam opens up (map tiles).
const BUS_STOP_AT := Vector2(113.2, 182.4)
## Where a new story starts: by the road, a few steps from the bus shelter.
const START_AT := Vector2(115.0, 183.6)
## Bruce's door, for the pin a new story starts with, and the island stump the axe is in.
const SHOP_AT := Vector2(70.5, 146.5)
const SHOP_PIN := "Bait shop"
const AXE_HINT := Vector2(27.0, 169.0)
const AXE_PIN := "Axe?"
const SELL_PRICE := {"plate": 4, "bottle": 2}   # what Bruce pays for old finds
## The first time you walk up to one of these, a thought (THOUGHT_TEXT): [where, reach].
const PLACES := {
	"home": [Vector2(79.0, 151.6), 3.0],
	"trailer": [Vector2(131.6, 167.4), 4.0],
	"wetland": [Vector2(86.0, 168.5), 3.5],
	"rookery": [Vector2(96.4, 121.8), 3.5],
	"boardwalk": [Vector2(125.5, 54.5), 3.5],
	"hideout": [Vector2(163.6, 97.2), 3.0],
}

## Story thoughts with no line from Booker yet.
const THOUGHT_TEXT := {
	"eviction": "Notice: 90 Days to Vacate. Land claimed by eminent domain. Remove all belongings.",
	"mailbox_home": "Hmm...\"The Bookers.\" I wonder where they ended up?",
	"mailbox_2": "These people just uprooted their whole lives...for nothing.",
	"mailbox_johnson": "[Booker: you read the name on the mailbox by the foundation east of the church: The Johnsons]",
	"research_sign": "\"Endangered Box Turtle breeding grounds. Do Not Enter.\" Seriously?",
	"photos": "Photos. These people look happy.",
	"antique_lure": "There's a lure down here. Did someone carve this?",
	"papers": "Everyone sold. I wonder if Bruce held out...",
	"hoax_proof": "Wow... They really did fake the turtles...",
	"home": "I feel drawn to this place, somehow...",
	"trailer": "Synergy. This must have been a field office for the survey.",
	"wetland": "There's no fish in this pond! Good for bait though...",
	"rookery": "Looks like the herons are happy out here...",
	"boardwalk": "Why build this all the way out here? For the deer?",
	"hideout": "Someone must have been camping out here...",
	"plane": "A plane...I have the sudden urge to complain about the flight path.",
	"axe_want": "[Booker: thought after the first time at the campfire: sticks won't last, you need an axe, Bruce might know where to get one]",
	"boat_want": "[Booker: thought when you see a good bass just past where you can cast: if only you had a boat]",
	"turner_fish": "Ugh...fish from mercury lake...",
	"jon_boat": "This thing is ruined. Definitely not getting it running...",
	"bus_tired": "I'm sick of taking the bus. There's got to be somewhere I can get a truck...",
	"truck": "This thing is in bad shape. But if I could find a few parts...these old Lyoto's can run on just about anything...",
	"truck_parts": "I think this is enough to get the truck running. I should check in with Bruce.",
	"truck_ready": "Well damn, he actually came through. This will make things much easier.",
	"trailer_want": "[Booker: thought when you've got the truck and enough cash for a jon boat, but nothing to tow it with]",
	"trailer_parts": "[Booker: thought when you've found both trailer tires and the hitch]",
	"trailer_ready": "[Booker: thought when Bruce has finished the trailer and it's by the lot]",
	"jon_launched": "[Booker: thought the first time you launch your own jon boat]",
	"bass_boat": "[Booker: thought looking at the used bass boat for sale out front of Harry's]",
	"prop_bent": "[Booker: thought the first time you hit a rock and bend the prop]",
	"prop_gone": "[Booker: thought when a rock takes the prop right off and you're left with the trolling motor]",
	"rock_scrape": "[Booker: thought when the hull scrapes over a rock, going slow enough to get away with it]",
	"lot_shut": "[Booker: thought when the ramp lot's gates are shut for the night, with or without your truck inside]",
	"old_ramp": "[Booker: thought on finding the old overgrown boat ramp by Hathaway Brook, the way in after hours]",
	"ticket": "[Booker: thought on finding a parking ticket from the environmental police on your windshield]",
	"ladder": "The fish ladder. It's filled with a bunch of crap.",
	"herring_done": "That should do it. Herring?! Nope, just a stick.",
	"herring_spring": "Well now I feel accomplished, I guess. Hopefully good food for the bass.",
	"herring_young": "Nice job, past me. The bass are going CRAZY!",
	"clams": "[Booker: thought on first seeing the little clams all over the shallows at Long Pond]",
	"acre_rock": "[Booker: thought when you finally find Acre Rock, just under the surface]",
	"old_road": "[Booker: thought on finding the old road that runs straight into the lake at Onota]",
	"gate_open": "[Booker: thought after opening the dam gate: it'll take a night for the lake to drop]",
	"lake_down": "[Booker: thought on waking to the lake 3 feet lower, mud all round the shore]",
	"road_walked": "[Booker: thought standing at the end of the old road, out in the middle of the lake]",
	"lake_back": "[Booker: thought when the lake's back up and the north end has far fewer weeds]",
	"lake_froze": "[Booker: thought on first stepping out onto the ice at Onota]",
	"first_hole": "[Booker: thought on drilling your first hole through the ice]",
	"ice_shack": "[Booker: thought on first fishing inside Wayne's ice shack]",
	"survey_all": "[Booker: thought when the last rock and clam bed are on the chart]",
	"shells_dig": "[Booker: thought on filling the first pail of empty clam shells]",
	"shells_spread": "[Booker: thought after spreading the last pail along Turner's shore]",
	"shells_done": "[Booker: thought when the shells have worked and the water's a bit better]",
	"plants_dig": "Yeah, this will do nicely. Should probably get a few more...",
	"plants_planted": "Well, let's see if this grows, or if the water just melts it... I'll give it a few days.",
	"plants_rooted": "I can't believe that worked. Score one for the \"white pickerelweed\" guy.",
}

## The 'Gwam's quest, the herring run (Booker 2026-12-21). The herring ladder at the dam is
## choked: walk up to it and Harry can be asked about it. Clear the junk out of its pools
## (and into the trash barrel in the ramp lot), swap the broken baffle for a board from the
## boatyard's scrap pile (pry bar), and clear the grate on the tunnel's tidal end. Done, the
## pond fishes better all year (more fish, bigger fish), herring schools fill the dam basin
## every spring and the young ones drop back out in fall (they never bite, they bring the
## big fish in), and Harry's Grindle rumors start; the Grindle isn't in the pond till then.
## The spring herring count at the ladder is optional: once a spring, for cash. Map tiles.
const GWAM := &"agawam_mill_pond"
const LONG_POND := &"long_pond"
const ONOTA := &"onota_lake"
const LOT_HOURS := Vector2(5.0, 20.0)      # the state ramp lot's gates are open between these hours
const LOT_WARN := 0.75                     # hours of warning before they shut on your truck
const LADDER_AT := Vector2(25.5, 234.5)
const LADDER_SEEN := 3.5
const LADDER_REACH := 1.8
## [id, kind, where]: one in each pool but the broken baffle's (Landmarks._fish_ladder's steps).
const LADDER_JUNK := [["lj0", "branch", Vector2(25.45, 233.3)], ["lj1", "bucket", Vector2(25.55, 233.78)],
	["lj2", "tire", Vector2(25.45, 234.74)], ["lj3", "branch", Vector2(25.5, 235.22)]]
const BAFFLE_AT := Vector2(25.5, 234.5)    # the broken baffle (between the 3rd and 4th pools)
const PLANK_AT := Vector2(12.6, 226.4)     # the boatyard's scrap pile
const BIN_AT := Vector2(16.6, 231.4)       # the trash barrel in the ramp lot
const GRATE_AT := Vector2(29.2, 236.5)     # the tunnel's grate on the tidal side of the highway
const GWAM_REACH := 1.6
## Where the herring stack up: the dam basin, the herring spot, up the old channel.
const HERRING_SPOTS := [Vector2(29.0, 229.5), Vector2(41.5, 209.5), Vector2(37.5, 203.0)]
const BOOST_SCHOOLS := 1.3   # more fish in the 'Gwam once the herring are back
const BOOST_WEIGHT := 1.12   # and bigger ones
const SPRING_RUN_ACT := 1.2  # fish feed harder while the herring are in (spring)
const COUNT_PAY := [5, 10, 20]   # the herring count: a rough count, a decent one, a close one
const GRINDLE_RUNGS := ["grindle1", "grindle2", "grindle3"]
const GRINDLE_AT := Vector2(74.5, 20.5)    # Maple Springs Brook inflow (agawam_mill_pond.tres legend_tile)
const GRINDLE_HOURS := Vector2(17.5, 21.5) # still evenings, around sundown

## The first mercury treatment (the 'Gwam local's tip, "gwam_water"): grow water plants in
## Turner's muck bottom. Dig clumps of pickerelweed out of the 'Gwam's shallows (shovel),
## carry them home, plant one in each bed along the West pond shallows, and once they've
## had ROOT_DAYS to take hold (not while the pond's frozen) it counts as one treatment.
## Map tiles: patches at the 'Gwam, beds at Turner. The patches are up the north arm toward
## the Maple Springs Brook inflow (Booker 2026-12-23: away from the ramp, so the quest has
## you explore), each at the bank of a narrow channel: reachable on foot or from a boat.
## One area pin only (_gwam_poll). Old saves keep the ids they've dug.
const PLANT_PATCHES := {"pp0": Vector2(71.4, 23.5), "pp1": Vector2(79.5, 32.5), "pp2": Vector2(70.4, 47.5), "pp3": Vector2(82.4, 62.5)}
const PLANT_PATCH_PIN := Vector2(76.0, 42.0)
const PLANT_BOAT_REACH := 2.3   # (from the boat's middle: the bow's closer)
const PLANT_BEDS := {"pb0": Vector2(30.5, 172.7), "pb1": Vector2(51.7, 173.5), "pb2": Vector2(44.7, 194.5), "pb3": Vector2(44.7, 205.5)}
const PLANT_REACH := 1.7
const ROOT_DAYS := 5
const PLANT_DIG_MIN := 20.0   # game minutes digging up a clump
const PLANT_SET_MIN := 15.0   # and setting one in the muck

## Long Pond's quest: one survey, the rocks from a boat and the invasive clam beds on foot in
## waders (Booker 2026-12-21). The spots come off the map ("lake_rock", "clam_bed": read_survey).
## Done, the rocks are buoyed and hold more and bigger fish (FishPopulation), and One Eyed
## Milton is about.
## Onota's quest, the drawdown: find the old road, ask Wayne, clear and free the gate at the
## dam (GATE_AT), and open it. The lake's down 3 ft from the next time you wake or arrive,
## for DRAW_DAYS days (lake_state, LakeMap._let_down). Once it's back up the north basin has
## fewer weeds and more pike, and the big one's there. Map tiles.
const OLD_ROAD_ENDS := [Vector2(113.0, 113.5), Vector2(173.3, 119.5)]
const ROAD_MIDDLE := [Vector2(137.0, 116.9), Vector2(146.0, 117.0)]   # either side of the boat gap
const GATE_AT := Vector2(208.35, 100.3)
const GATE_REACH := 1.8
const GATE_JUNK := [["gj0", "branch", Vector2(207.55, 99.6)], ["gj1", "branch", Vector2(207.4, 100.4)],
		["gj2", "tire", Vector2(207.6, 101.1)]]
const DRAW_DAYS := 4
const PIKE_RUNGS := ["pike1", "pike2"]
const PIKE_AT := Vector2(144.5, 94.5)      # the hole by Thomas Island (onota_lake.tres legend_tile)
const PIKE_HOURS := Vector2(6.0, 11.0)
const PIKE_BOOST := 1.6                    # more northern pike once the weeds are thinned
const LAKEHOUSE_AT := Vector2(44.0, 211.0) # Wayne's, on the west shore
const LAKEHOUSE_REACH := 2.4
## Winter (Onota's the one lake that freezes): Wayne's shack out on the ice off the lakehouse,
## over 35 feet of water, with a hole kept open inside. Yours to use once he's lent you the lakehouse.
const SHACK_AT := Vector2(55.5, 208.5)
const SHACK_REACH := 1.7
const HOLE_REACH := 1.1        # tiles: how near a hole you stand to fish it
const HOLE_GAP := 1.6          # tiles between holes
const HOLE_MIN_M := 0.6        # no hole over less water than this
const LAKEHOUSE_BERTH := Vector2(48.5, 210.5)   # the water off the end of his dock
const ROCK_REACH := 3.6       # tiles from the boat to a rock you can mark
const ACRE_REACH := 2.0       # (Acre Rock is truly hidden: you have to be right on it)
const ROCK_NEAR := 4.5        # rocks this close to the one you mark go on the chart with it
const MARK_SPEED := 26.0      # px/s: too fast to look for rocks
const ACRE_AT := Vector2(91.43, 299.05)
const CLAM_REACH := 2.2
const CLAM_SEEN := 3.0
const CLAM_MIN := 10.0        # game minutes raking up a sample
const SURVEY_PAY := 150
const MILTON_RUNGS := ["milton1", "milton2"]
const MILTON_AT := Vector2(81.5, 14.5)     # up the Snake River (long_pond.tres legend_tile)
const MILTON_HOURS := Vector2(5.0, 9.0)
## The second treatment (the Long Pond local's tip, "lp_shells"): empty clam shells, spread
## down the shore below the inlet the barrel leaked into. Like the plants, it takes some days.
const SHELL_PAILS := 4
const SHELL_BEDS := {"sb0": Vector2(79.4, 12.5), "sb1": Vector2(78.4, 22.5), "sb2": Vector2(78.4, 34.5), "sb3": Vector2(80.4, 45.5)}
const SHELL_DAYS := 5
const SHELL_MIN := 15.0

## Bampy's ladder (map tiles): the rusted Jeep in the woods, and the deep end of the
## Swimming Hole where the other Jeep sank (and where he lives).
## The old truck (Booker's truck loop, 2026-12-19): it sits in the woods off the old dirt
## road; after a few bus rides you'd rather not ride forever (TRUCK_AFTER_TRIPS); Bruce
## remembers it; you find its parts around the pond, pay for his mechanic friend Joe, and
## next morning it's in the bait shop lot. Optional. It drives you between lakes and
## carries the canoe in the bed (main.gd, TruckMenu). Map tiles.
const TRUCK_WRECK_AT := Vector2(36.5, 110.6)
const TRUCK_HINT := Vector2(35.0, 112.0)   # Bruce's rough idea of where it is
const TRUCK_REACH := 2.0
const TRUCK_AFTER_TRIPS := 4               # bus rides (each way counts) before you've had enough
const JOE_PRICE := 60
const JOE_READY_MIN := 8.0 * 60.0          # the morning after you pay
## The parts it's missing: [label, where]. Short labels; they only show once you've seen the truck.
const TRUCK_PARTS := {
	"battery": ["Battery", Vector2(130.6, 166.0)],      # by the SynergyCo field trailer
	"tire": ["Spare tire", Vector2(71.0, 165.2)],       # in the junk by the jeep in the woods
	"gas_can": ["Gas can", Vector2(138.6, 38.6)],       # out on the deer point, NE
	"plugs": ["Spark plugs", Vector2(124.2, 53.4)],     # where the old boardwalk starts, NE bog
}
const PART_REACH := 1.3
## Where to look for each part: the journal's short note and a pencil pin on the map, a little off
## the exact spot (close, not exact). Pinned when you first look at the truck.
const PART_HINTS := {
	"battery": ["SynergyCo trailer", Vector2(129.0, 164.5)],
	"tire": ["by the old jeep", Vector2(72.5, 166.5)],
	"gas_can": ["deer point", Vector2(137.0, 40.0)],
	"plugs": ["old boardwalk", Vector2(125.5, 52.0)],
}
## Too heavy to carry (Booker, 2026-12-19): these go on the hand cart and get wheeled to
## the truck (Square sets the cart down; by the truck, the part goes in).
const TRUCK_HEAVY := ["battery", "tire"]
const DELIVER_REACH := 2.6
## The boat trailer (Booker's trailer loop): once the truck runs and you've got the price
## of a jon boat, you want one. Bruce has a frame; find two tires and a hitch around
## Turner, pay him to weld it, and next morning it's beside the lot. Back the truck up to
## it to hitch it (hold Square by it). Harry sells you a jon boat onto it, and you back it
## down the ramp yourself (Truck._tow, main.gd). Map tiles.
const WELD_PRICE := 40
const TRAILER_PARTS := {
	"hitch": ["Hitch", Vector2(103.6, 179.6), "by the U.S.S. Boat", Vector2(105.0, 181.0)],
	"tire_a": ["Trailer tire", Vector2(134.4, 168.2), "SynergyCo trailer", Vector2(133.0, 169.0)],
	"tire_b": ["Trailer tire", Vector2(90.4, 186.4), "sand pit", Vector2(89.0, 187.5)],
}
const TRAILER_HOME := Vector2(78.6, 149.3)   # its tongue, by the road at the end of the lot
const HITCH_SNAP := 1.4         # tiles from the ball to the tongue that it'll hook up
const LAUNCH_DEPTH := 0.15      # or, off any bank, this deep (tiles of water as drawn)
const LAUNCH_WET := 0.8         # tiles past the waterline the axle has to be to float the boat
const LOAD_REACH := 2.6         # and how close the boat has to be to winch it on
## Parking tickets (Booker, 2026-12-21): only at a ramp or in its lot, never on the road.
const FINE := {"ramp": 40, "lot": 25}
const TICKET_WAIT := {"ramp": 45.0, "lot": 80.0}   # game minutes before the officer comes by
const TICKET_HOURS := Vector2(6.0, 20.0)
const TICKET_AWAY := 9.0        # tiles off you have to be (you'd have moved it)
## Where the truck parks on each lake: [tile, yaw]. Turner: the bait shop lot's first
## spot (the barrel's pickup is the middle one); the 'Gwam: the yard by the ramp.
const TRUCK_PARK := {
	&"turner_pond": [Vector2(67.8, 149.9), -PI / 2.0],
	&"agawam_mill_pond": [Vector2(21.5, 223.4), PI],
	&"route_turner_gwam": [Vector2(4.0, 32.9), -0.124],
	&"long_pond": [Vector2(157.15, 335.35), PI / 2.0],
	&"route_turner_longpond": [Vector2(39.1, 456.0), 1.438],
	&"onota_lake": [Vector2(142.15, 199.35), PI / 2.0],
	&"route_turner_onota": [Vector2(756.0, 28.0), -3.115],
}
## Which way each lake is from Turner (the road you drive off on), and where each lake's
## roads come in: map -> {edge: [tile, yaw]} (yaw as in TRUCK_PARK). Turner: New Plainville
## Rd heads northeast (east), Old Fall River Rd west, Shawmut Ave north; the 'Gwam: the
## highway along the bottom comes in from the west (from Turner).
const LAKE_DIR := {&"agawam_mill_pond": "east", &"long_pond": "north", &"onota_lake": "west"}
## The drives between places (route maps, driven in the truck: tools/gen_route.py): which
## lake's road leads onto one, and where each end of it comes out.
const ROUTE_FOR := {&"agawam_mill_pond": &"route_turner_gwam", &"long_pond": &"route_turner_longpond",
	&"onota_lake": &"route_turner_onota"}
const ROUTES := {&"route_turner_gwam": {"west": &"turner_pond", "east": &"agawam_mill_pond"},
	&"route_turner_longpond": {"south": &"turner_pond", "north": &"long_pond"},
	&"route_turner_onota": {"east": &"turner_pond", "west": &"onota_lake"}}
const OPPOSITE := {"north": "south", "south": "north", "east": "west", "west": "east"}
const TRUCK_GATES := {
	&"turner_pond": {"east": [Vector2(172.0, 154.6), -2.817], "west": [Vector2(4.0, 216.5), -0.199],
		"north": [Vector2(4.2, 5.0), -1.171]},
	&"agawam_mill_pond": {"west": [Vector2(4.0, 234.2), 0.0]},
	&"route_turner_gwam": {"west": [Vector2(4.0, 32.9), -0.124], "east": [Vector2(716.0, 27.0), -3.276]},
	&"long_pond": {"south": [Vector2(112.4, 395.8), 1.419]},
	&"route_turner_longpond": {"south": [Vector2(39.1, 456.0), 1.438], "north": [Vector2(34.3, 4.0), -1.351]},
	&"onota_lake": {"east": [Vector2(234.0, 231.1), -3.393]},
	&"route_turner_onota": {"west": [Vector2(4.0, 36.5), -0.124], "east": [Vector2(756.0, 28.0), -3.115]},
}
const JEEP_AT := Vector2(72.4, 163.7)
const JEEP_SEEN := 3.0
const SWIM_HOLE := Vector2(60.5, 181.0)
const BAMPY_HOME := Vector2(61.0, 182.5)
const INLET_FROGS := Vector2(84.0, 4.0)   # where the frogs come back once the barrel's gone
const BIG_SNAP_LB := 3.0   # losing a fish this big to the line counts for rumor 6
const LARGEMOUTH_FOR_2 := 5
## Summer fish are sluggish in a pond with no flow (no oxygen) until the dam runs.
const STILL_SUMMER := 0.7
const FLOWING_SUMMER := 1.1
## Until the water's treated, a Turner fish only half fills you.
const TURNER_FILL := 0.5

## Where the dam is (map tiles): the spillway on Old Fall River Rd.
const DAM_AT := Vector2(37.5, 220.5)
const THOUGHT_REACH := 6.0
## The jam packed into the spillway's intake: a fallen tree, junk, and the log wedged
## in the box that needs the pry bar. Map tiles.
const DAM_TREE := Vector2(36.2, 219.8)
const DAM_LOG := Vector2(37.5, 219.75)
const DAM_JUNK := [["dj0", "tire", Vector2(36.8, 220.1)], ["dj1", "cart", Vector2(38.5, 219.9)], ["dj2", "tire", Vector2(38.1, 219.5)], ["dj3", "scrap", Vector2(37.0, 219.4)]]
const DAM_REACH := 2.8   # (from the dam road: the jam sits in the water against the spillway)
## The old canoe, overturned in the woods at the end of the overgrown trail west of
## the Swimming Hole, and the barrel, half buried by the inlet riffle. Map tiles.
const CANOE_AT := Vector2(51.5, 202.5)
const CANOE_HINT := Vector2(50.0, 201.0)   # Bruce's rough idea of where it is
const BARREL_AT := Vector2(84.2, 4.6)
const BARREL_SEEN := 5.0
## Where the barrel waits for the hazmat pickup: the bait shop's dirt lot.
const PICKUP_AT := Vector2(71.0, 149.2)
const PICKUP_REACH := 3.0
const PICKUP_EVERY := 7   # days
## The truck parked in the lot with the barrel in its bed counts too: the crew takes it
## off the tailgate (truck within this many tiles of PICKUP_AT).
const PICKUP_TRUCK_REACH := 4.5
## The canoe takes the barrel (Booker, 2026-12-21: it's nowhere near a road): the canoe
## floating within this many tiles of it, you load it in; Square-hold by the canoe takes
## it back out onto the bank.
const CANOE_LOAD_REACH := 2.6

## The hand cart is a thing in the world (Booker, 2026-12-21), not just a tool you own:
## it waits where you parked it (any lake), you take its handle to push it, and it has its
## own slot in the truck bed so it always comes along. Bought from Bruce, it waits at the
## east end of the bait shop lot.
const CART_HOME := Vector2(74.9, 149.6)
const CART_REACH := 1.0      # tiles from its grip that Square takes the handle
const CART_AHEAD := 0.6      # while pushed, the cart is this far ahead of you (HandCart.REACH)
## Water clearing: stage 3, 4, 5 come with this many treatments done.
const TREATMENT_STAGES := [2, 4, 6]

## Set false by tests so a fresh start doesn't play the opening.
var auto_intro: bool = not (OS.get_cmdline_args().has("-s") or OS.get_cmdline_args().has("--script"))
## The shopkeeper talks before you shop (off in the older tests, which go straight to the wall).
var talks: bool = auto_intro

var intro_seen := false
var met_keeper := false
var goals := {}          # id -> {"state": "open"|"done", "steps": [step ids done], "day": n}
var rumors := {}         # id -> {"state": "heard"|"followed"|"confirmed"|"busted", "day": n}
var tips := {}           # id -> {"state": "heard"|"got"|"applied", "day": n}
var found := {}          # id -> {"day": n}
var thoughts_had: Array = []
var pinned := ""
var unread := false      # something new since the journal was last opened
var flags := {}          # "dam_tree", "dam_flowing", "barrel_found", "canoe_found", ...
var dam_junk_taken: Array = []
var treatments := 0      # mercury treatments applied (part 3)
## The canoe in story mode: on land (overturned) or in the water, where it was left.
var canoe_spot := Vector2.INF      # map px; INF: still where it was hidden
var canoe_heading := 0.0
var canoe_ashore := true
## The barrel: "buried", "dug", "wrapped", "carried" (on the hand cart), "down" (set
## down), "canoe" (riding in the canoe), "bed" (in the truck bed), "lot", "gone".
var barrel := "buried"
var barrel_spot := Vector2.INF     # map tiles, once moved

var _poll_t := 0.0
var player_tile := Vector2.INF   # set by main.gd each frame (map tiles)
var boat_ref: Node2D              # the canoe (main.gd), so a save knows where it was left
var boat_map := &""             # the map that boat is on (mid-travel GameState.map_id is already the next one)
var catches := 0                   # fish caught at Turner in story mode (the boat, far_bass_due)
var largemouth := 0                # largemouth caught in story mode (rumor 2)
var trophies := {}                 # "bampy" -> "real" (kept and mounted) | "replica" (released)
var taken: Array = []              # LOOKS ids picked up or searched (once)
var old_finds := {}                # "plate"/"bottle" -> how many you're carrying to sell
var truck := "wreck"               # "wreck" (in the woods) | "towed" (Joe has it) | "ready"
var truck_parked := {}            # map id -> [tile, yaw] where you last left the truck
var truck_parts: Array = []        # TRUCK_PARTS ids picked up
var truck_ready_day := -1          # the day Joe's done (from JOE_READY_MIN)
var truck_at: StringName = &""     # the lake the truck is parked at, once it runs
var canoe_in_bed := false          # the canoe strapped in the truck bed (it goes where the truck goes)
var trailer := ""                  # "" (none) | "welding" | "ready"
var trailer_parts: Array = []      # TRAILER_PARTS ids found
var trailer_ready_day := -1
var trailer_hitched := false       # on the truck (then it's wherever the truck is)
var trailer_heading := 0.0         # which way it points (map angle)
var trailer_map := &""             # left standing: which lake, and where its tongue is (tiles)
var trailer_spot := Vector2.INF
var jon := ""                      # your own jon boat: "" | "trailer" | "water"
var hull := &"jon"                 # what your own boat is: "jon", or "bass" once you've traded up
var prop := ""                     # the bass boat's: "" | "bent" | "sheared"
var jon_map := &""                 # in the water: which lake, where (map px) and its heading
var jon_spot := Vector2.INF
var jon_heading := 0.0
var fines := {}                    # map id -> dollars owed
var ticket := false                # one on the windshield you haven't seen yet
var parked_min := -1.0             # when you last got out of the truck (-1: already ticketed there)
var cart_part := ""                # a heavy truck part on the hand cart, being wheeled ("" none)
## The hand cart: which lake it's on and where (tiles, heading as a map angle), whether
## you've got hold of it, or whether it's in its slot in the truck.
var cart_map := &""
var cart_spot := Vector2.INF
var cart_yaw := 0.0
var cart_held := false
var cart_in_truck := false
var part_spots := {}               # heavy part id -> Vector2 tiles, where it was set down off the cart
var asked_water := 0               # times you've asked Bruce about the water
var harry_swap := 0                # HARRY_SWAP stories told so far
var ladder_taken: Array = []       # LADDER_JUNK ids pulled out of the ladder
var ladder_binned := 0             # how many of them are in the trash barrel
var plank := ""                    # "" at the scrap pile | "carried" | "fit" (the new baffle)
var count_year := -1               # the year of the last spring herring count
var plants_dug: Array = []         # PLANT_PATCHES ids dug up at the 'Gwam
var cuttings := 0                  # clumps you're carrying home
var beds := {}                     # PLANT_BEDS id -> the day it was planted
var plants_rooted := false         # the plants took hold: one treatment
var _grow_day := -1
var lake_rocks: Array = []         # this map's "lake_rock" spots: [pos (tiles), half its size]
var clam_beds: Array = []          # and its "clam_bed" spots (tiles)
var rocks_marked: Array = []       # indices into lake_rocks on the chart (Long Pond)
var clams_mapped: Array = []       # and into clam_beds
var lead_day := -1                 # the last day Bruce gave you a big lead (lead_free)
var survey_hint_day := -1          # the last day Ralph pointed you somewhere
var gate_junk: Array = []          # GATE_JUNK ids pulled off Onota's gate
var gate_day := -1                 # the day you last opened the gate
var ice_map: LakeMap = null        # the lake you're at, while it's frozen over (null otherwise)
var ice_holes: Array[Vector2] = [] # holes you've drilled in it (tiles): they skin over at a sleep or a load
var lake_now := ""                 # how Onota's drawn right now (LakeMap.state; set by main)
var shells_dug: Array = []         # clam_beds indices you've filled a pail from
var pails := 0                     # full pails you're carrying home
var shell_beds := {}               # SHELL_BEDS id -> the day it was spread
var shells_settled := false        # it worked: one treatment


func active() -> bool:
	return not GameState.free_fish


## A new story: the note in the journal, the envelope mystery, and the first goal.
func begin() -> void:
	if not goals.is_empty():
		return
	add_find("note", false)
	hear_rumor("envelope", false)
	open_goal("bait_shop", false)
	unread = false


## An older save from before story mode: what's already done counts as done.
func adopt_old_save() -> void:
	intro_seen = true
	begin()
	flags["canoe_found"] = true   # (it was already at the dock)
	canoe_ashore = false
	if not GameState.owned_rods.is_empty():
		met_keeper = true
		finish_goal("bait_shop", false)
		open_goal("first_fish", false)
		open_goal("camp", false)


# ------------------------------------------------------------ goals

func goal_open(id: String) -> bool:
	return goals.has(id) and goals[id].state == "open"


func goal_done(id: String) -> bool:
	return goals.has(id) and goals[id].state == "done"


func open_goal(id: String, cue := true) -> void:
	if goals.has(id) or not GOALS.has(id):
		return
	goals[id] = {"state": "open", "steps": [], "day": WorldClock.day}
	_added("Goals", id, cue)


func tick_step(id: String, step: String) -> void:
	if not goal_open(id) or step in goals[id].steps:
		return
	goals[id].steps.append(step)
	var all := true
	for s in GOALS[id].get("steps", []):
		if not s[0] in goals[id].steps:
			all = false
	if all and GOALS[id].has("steps") and id != "dam":   # (the dam goal closes when the water runs)
		finish_goal(id)
	else:
		changed.emit()


func finish_goal(id: String, cue := true) -> void:
	if not goals.has(id):
		goals[id] = {"state": "open", "steps": [], "day": WorldClock.day}
	if goals[id].state == "done":
		return
	goals[id].state = "done"
	if pinned == id:
		pinned = ""
	if cue:
		Sfx.play("ui_journal_write_01", 0.45)
	_after_goal(id)
	changed.emit()


## What opens up when a goal is checked off.
func _after_goal(id: String) -> void:
	match id:
		"bait_shop":
			open_goal("first_fish")   # (making camp comes later in the day: _camp_time)
		"camp":
			open_goal("axe")   # (on_fire_menu has usually opened it already)
		"axe":
			map_unhint.emit(AXE_PIN)
		"first_fish":
			open_goal("ask_water")
		"ask_water":
			open_goal("dam")
		"herring":
			set_flag("herring_run")
			think_once("herring_done")


## The goal shown as the current one: the pinned goal, or the oldest open one.
func current_goal() -> String:
	if pinned != "" and goal_open(pinned):
		return pinned
	for id in GOAL_ORDER:
		if goal_open(id):
			return id
	return ""


func goal_label(id: String) -> String:
	return String(GOALS[id].label) if GOALS.has(id) else ""


## What to do next for a goal: its first step not done yet ("" if it has none).
func goal_next(id: String) -> String:
	if goal_open(id):
		for s in GOALS[id].get("steps", []):
			if not s[0] in goals[id].steps:
				var wait: bool = id == "axe" and s[0] == "ask" and not lead_free()
				return String(s[1]) + (" tomorrow" if wait else "")
	return ""


## The first time you've been at the campfire (CookMenu): sticks won't do for long, so off
## to Bruce about an axe.
func on_fire_menu() -> void:
	if not active() or HomeBase.has_axe or goals.has("axe"):
		return
	open_goal("axe")
	think_once("axe_want")


## The first day is for fishing (Booker, 2026-12-26): making camp comes up toward evening.
const CAMP_FROM := 17 * 60   # minutes; or any time from the day after


func _camp_time() -> void:
	if goals.has("camp") or not goals.has("first_fish"):
		return
	if WorldClock.minutes >= CAMP_FROM or WorldClock.day > int(goals.first_fish.day):
		open_goal("camp")


## Wanting a boat: after a few fish, a good bass shows itself just past where your lure can
## get from shore (UnderwaterView.stage_far_bass). Only then can Bruce be asked about one.
const BOAT_AFTER := 3   # fish caught at Turner


func far_bass_due() -> bool:
	return active() and GameState.at_home() and catches >= BOAT_AFTER and not flag("boat_want") and not _boat_known()


func _boat_known() -> bool:
	return rumors.has("canoe") or flag("canoe_found")


func on_far_bass() -> void:
	if flag("boat_want") or not active():
		return
	set_flag("boat_want")
	think_once("boat_want")
	open_goal("boat")


func boat_ask_ready() -> bool:
	return met_keeper and not flag("canoe_found") and (flag("boat_want") or rumors.has("canoe"))


## Bruce gives one big lead a day (Booker, 2026-12-26: day one went too fast): the canoe,
## the axe, a Bampy story or the jon boat. Asking again about one you've had is free.
func lead_free() -> bool:
	return lead_day != WorldClock.day


func axe_ask_ready() -> bool:
	return goal_open("axe") and not "ask" in goals.axe.steps and not HomeBase.has_axe


func on_asked_axe() -> void:
	lead_day = WorldClock.day
	tick_step("axe", "ask")
	map_hint.emit(AXE_HINT, AXE_PIN)


# ------------------------------------------------------------ flags and the water

func flag(id: String) -> bool:
	return bool(flags.get(id, false))


func set_flag(id: String) -> void:
	if not flag(id):
		flags[id] = true
		changed.emit()


## 0..5: how far the cleanup has come (Booker's five stages): the dam running, the
## barrel gone, then 2, 4 and 6 treatments.
func water_stage() -> int:
	var n := 0
	if flag("dam_flowing"):
		n += 1
	if barrel == "gone":
		n += 1
	for t in TREATMENT_STAGES:
		if treatments >= t:
			n += 1
	return n


## The bait shop fixes itself up as the pond comes back: 0 run down .. 3 kept nice.
func shop_level() -> int:
	if not active():
		return 2
	return [0, 1, 1, 2, 2, 3][clampi(water_stage(), 0, 5)]


# ------------------------------------------------------------ rumors, tips, finds

func hear_rumor(id: String, cue := true) -> void:
	if rumors.has(id) or not RUMORS.has(id):
		return
	rumors[id] = {"state": "heard", "day": WorldClock.day}
	_added("Rumors", id, cue)


func learn_tip(id: String, cue := true) -> void:
	if tips.has(id) or not TIPS.has(id):
		return
	tips[id] = {"state": "heard", "day": WorldClock.day}
	_added("Tips", id, cue)
	if id == "gwam_water":
		open_goal("plants", cue)   # (_gwam_poll pins the area)
	elif id == "lp_shells":
		open_goal("shells", cue)


func add_find(id: String, cue := true) -> void:
	if found.has(id) or not FINDS.has(id):
		return
	found[id] = {"day": WorldClock.day}
	_added("Finds", id, cue)


func _added(tab: String, id: String, cue: bool) -> void:
	if cue:
		unread = true
		Sfx.play("ui_journal_write_01", 0.35)
		entry_added.emit(tab, id)
	changed.emit()


## The journal's entries for one tab: [{id, label, body, state, steps}].
func entries(tab: String) -> Array:
	var out: Array = []
	match tab:
		"Goals":
			for id in GOAL_ORDER:
				if goals.has(id):
					var steps: Array = []
					for s in GOALS[id].get("steps", []):
						steps.append([s[1], s[0] in goals[id].steps])
						if id == "truck" and s[0] == "parts" and flag("saw_truck"):
							for pid in TRUCK_PARTS:   # each part and where to look, ticked as it's found
								steps.append(["   %s (%s)" % [TRUCK_PARTS[pid][0], PART_HINTS[pid][0]], pid in truck_parts])
						if id == "trailer" and s[0] == "parts" and flag("trailer_asked"):
							for pid in TRAILER_PARTS:
								steps.append(["   %s (%s)" % [TRAILER_PARTS[pid][0], TRAILER_PARTS[pid][2]], pid in trailer_parts])
					out.append({"id": id, "label": GOALS[id].label, "body": GOALS[id].body, "state": goals[id].state, "steps": steps})
		"Rumors":
			for id in RUMORS:
				if rumors.has(id):
					out.append({"id": id, "label": RUMORS[id].label, "body": RUMORS[id].body, "state": rumors[id].state, "steps": []})
		"Tips":
			for id in TIPS:
				if tips.has(id):
					out.append({"id": id, "label": TIPS[id].label, "body": TIPS[id].body, "state": tips[id].state, "steps": []})
		"Finds":
			for id in FINDS:
				if found.has(id):
					out.append({"id": id, "label": FINDS[id].label, "body": FINDS[id].body, "state": "found", "steps": []})
	return out


# ------------------------------------------------------------ hooks

## The shopkeeper hands over his granddaughter's old rod.
func on_rod_gift() -> void:
	met_keeper = true
	GameState.give_rod(GameState.START_ROD)
	finish_goal("bait_shop")


func on_catch(species_id := "", legend := "", released := false) -> void:
	if not active():
		return
	if goal_open("first_fish"):
		finish_goal("first_fish")
	if GameState.at_home():
		catches += 1
	if GameState.map_id == ONOTA:
		tick_step("onota", "fish")
		if species_id == "northern_pike" and legend == "" and rumors.has("pike1"):
			set_flag("onota_pike")   # (Wayne's last rung)
		if legend != "":
			on_big_pike()
	if GameState.map_id == LONG_POND:
		tick_step("longpond", "fish")
		if species_id == "chain_pickerel" and legend == "" and rumors.has("milton1"):
			set_flag("lp_pickerel")   # (Ralph's last Milton rung)
		if legend != "":
			on_milton()
	if GameState.map_id == &"agawam_mill_pond":
		tick_step("gwam", "fish")
		if species_id == "bowfin" and legend == "" and rumors.has("grindle2"):
			set_flag("gwam_bowfin")   # (Harry's last Grindle rung)
		if legend != "":
			on_grindle()
	if species_id == "largemouth" and legend == "":
		largemouth += 1
		changed.emit()


## Sold fish at the shop (rumor 1 is ready the first time).
func on_sold_fish() -> void:
	set_flag("sold_fish")


## Live bait bought, or baitfish trapped (rumor 5).
func on_live_bait() -> void:
	set_flag("live_bait")


## A fish broke the line (rumor 6 if it was a big one).
func on_snap(weight_lb: float) -> void:
	if weight_lb >= BIG_SNAP_LB:
		set_flag("big_snap")


## Bampy landed: keep him (a real mount) or let him go (a replica mount).
func on_bampy(kept: bool) -> void:
	trophies["bampy"] = "real" if kept else "replica"
	set_flag("bampy_caught")
	if kept:
		set_flag("bampy_kept")
	add_find("bampy")
	for r in BAMPY_RUNGS:
		if rumors.has(r):
			rumors[r].state = "confirmed"
	changed.emit()


## A thought the first time something happens (THOUGHT_TEXT).
func think_once(id: String) -> void:
	if not active() or id in thoughts_had:
		return
	thoughts_had.append(id)
	thought.emit(String(THOUGHT_TEXT.get(id, id)))


# ------------------------------------------------------------ Bampy's ladder

## The next rung Bruce can tell you about ("" if nothing's new): each one needs the one
## before it, and something you did.
func bampy_next() -> String:
	if not active() or flag("bampy_caught"):
		return ""
	for i in BAMPY_RUNGS.size():
		var r: String = BAMPY_RUNGS[i]
		if rumors.has(r):
			continue
		var ready := false
		match r:
			"bampy1": ready = flag("sold_fish") and _boat_known()   # (the boat comes first)
			"bampy2": ready = largemouth >= LARGEMOUTH_FOR_2
			"bampy3": ready = found.has("jeep")
			"bampy4": ready = rumors.has("bampy3") and WorldClock.day > int(rumors.bampy3.day)   # (the photo, a day later)
			"bampy5": ready = flag("live_bait")
			"bampy6": ready = flag("big_snap")
		return r if ready else ""
	return ""


## Bruce tells the next rung: the rumor goes in the journal, with a pencil mark where
## it fits, and the last one puts heavier line on his shelf.
func tell_bampy(r: String) -> void:
	lead_day = WorldClock.day
	hear_rumor(r)
	match r:
		"bampy2":
			map_hint.emit(SWIM_HOLE, "Old pit")
		"bampy3":
			map_hint.emit(BAMPY_HOME, "?")
		"bampy6":
			set_flag("heavy_line")


## Can Bampy bite yet? Only once the dam runs and you've heard about the Jeep, so a lucky
## early hookup doesn't skip the story. (Always outside story mode.)
func bampy_can_bite() -> bool:
	if not active():
		return true
	return flag("dam_flowing") and rumors.has("bampy3") and not flag("bampy_kept")


## Does this map's legendary live in the lake today? (FishPopulation.) Never in Free Fish
## (Booker 2026-12-21: no legendaries there); the Grindle only once the herring are back.
func legend_here() -> bool:
	if GameState.free_fish:
		return false
	if GameState.map_id == GWAM:
		return flag("herring_run")
	if GameState.map_id == LONG_POND:
		return flag("charted")
	if GameState.map_id == ONOTA:
		return flag("drawdown_done") and lake_now == "thin"
	return true


## Can the map's legendary bite right now? (UnderwaterView leaves it out of a cast if not.)
func legend_can_bite() -> bool:
	if not active():
		return false
	if GameState.at_home():
		return bampy_can_bite()
	if GameState.map_id == GWAM:
		return grindle_can_bite()
	if GameState.map_id == LONG_POND:
		return milton_can_bite()
	if GameState.map_id == ONOTA:
		return pike_can_bite()
	return true


# ------------------------------------------------------------ the cleanup paying off

## Fish activity: in summer a pond with no flow is short of oxygen until the dam runs.
func activity_mult() -> float:
	if herring_season() == "run":
		return SPRING_RUN_ACT
	if not active() or WorldClock.season != 1 or not GameState.at_home():
		return 1.0   # (the still-water summer is Turner's; other lakes have their flow)
	return FLOWING_SUMMER if flag("dam_flowing") else STILL_SUMMER


## How much a cooked Turner fish fills you: half until the water's been treated.
func fish_fill_mult() -> float:
	if not active() or water_stage() >= 5:
		return 1.0
	return TURNER_FILL


## The inlet riffle fills minnow traps faster, but not while the barrel's leaking there.
func riffle_ok() -> bool:
	return not active() or barrel == "gone"


## What Bruce says when you ask about the water now: [your line, his line], following
## how far the cleanup has come.
func water_talk() -> Array:
	var you: String = SHOP.water_ask if asked_water == 0 else SHOP.water_ask_again
	var key := "water_reply"
	if water_stage() >= 5:
		key = "water_clean"
	elif treatments > 0:
		key = "water_treating"
	elif tips.has("gwam_water"):
		key = "water_tip"
	elif flag("dam_flowing") and barrel == "gone":
		key = "water_both"
	elif barrel == "gone":
		key = "water_barrel"
	elif flag("dam_flowing"):
		key = "water_dam"
	elif asked_water > 0:
		key = "water_again"
	return [you, SHOP[key]]


func on_asked_water() -> void:
	asked_water += 1
	changed.emit()
	if goal_open("ask_water"):
		finish_goal("ask_water")


## Can you ask Bruce about the jon boat? (seen it, sold him fish once, not asked yet)
## The Bruce/Harry story swap: who's up next ("bruce", "harry", or "" before you've met
## Harry and once it's all told).
func swap_turn() -> String:
	if not active() or not flag("met_harry") or harry_swap >= HARRY_SWAP.size():
		return ""
	return HARRY_SWAP[harry_swap][0]


func swap_line() -> String:
	return HARRY_SWAP[harry_swap][1]


func swap_done() -> bool:
	return harry_swap >= HARRY_SWAP.size()


func on_swap_told() -> void:
	harry_swap = mini(harry_swap + 1, HARRY_SWAP.size())
	changed.emit()


func jon_boat_ready() -> bool:
	return flag("saw_jon_boat") and flag("sold_fish") and not flag("gwam_unlocked")


## He only tells the story once the water's moving: the jam in the Shawmut culvert is cut out.
func jon_boat_jammed() -> bool:
	return not HomeBase.culvert_clear


## Bruce's story about the U.S.S. Boat: the 'Gwam opens up, and the bus stop goes on the map.
func on_asked_jon_boat() -> void:
	lead_day = WorldClock.day
	set_flag("gwam_unlocked")
	Sfx.play("ui_spot_found_01", 0.5, 0.0)
	if not &"agawam_mill_pond" in GameState.unlocked_maps:
		GameState.unlocked_maps.append(&"agawam_mill_pond")
	open_goal("gwam")
	map_hint.emit(BUS_STOP_AT, "Bus stop")


## Long Pond opens up once the 'Gwam's herring run is back: Harry tells you about it.
func long_pond_ready() -> bool:
	return at_gwam() and flag("herring_run") and flag("saw_bass_boat") and not flag("longpond_unlocked")


func on_asked_long_pond() -> void:
	tick_step("bassboat", "ask")
	set_flag("longpond_unlocked")
	Sfx.play("ui_spot_found_01", 0.5, 0.0)
	if not LONG_POND in GameState.unlocked_maps:
		GameState.unlocked_maps.append(LONG_POND)
	open_goal("longpond")


## Walking into Ralph's after the chart's done: a mounted pike has turned up on his wall.
func on_shop_open() -> void:
	if active() and GameState.map_id == LONG_POND and flag("charted") and not flag("pike_up"):
		set_flag("pike_up")


## Onota opens up once you ask Ralph about that pike.
func onota_ready() -> bool:
	return active() and GameState.map_id == LONG_POND and flag("pike_up") and not flag("onota_unlocked")


func on_asked_onota() -> void:
	set_flag("onota_unlocked")
	Sfx.play("ui_spot_found_01", 0.5, 0.0)
	if not ONOTA in GameState.unlocked_maps:
		GameState.unlocked_maps.append(ONOTA)
	open_goal("onota")


## The shopkeeper's words at the lake you're on (away from Turner).
func counter(base: Dictionary) -> Dictionary:
	match GameState.map_id:
		LONG_POND: return base.merged(RALPH, true)
		ONOTA: return base.merged(WAYNE, true)
	return base


## Are the state ramp lot's gates shut now?
static func lot_shut() -> bool:
	var h := WorldClock.hour()
	return h < LOT_HOURS.x or h >= LOT_HOURS.y


## Off the bus at another lake (the journal's 'Gwam goal).
func on_arrived(map_id: StringName) -> void:
	if map_id == &"agawam_mill_pond":
		tick_step("gwam", "bus")
	if map_id == LONG_POND:
		tick_step("longpond", "go")
	if map_id == ONOTA:
		tick_step("onota", "go")
	if GameState.bus_trips >= TRUCK_AFTER_TRIPS and truck == "wreck" and not goals.has("truck"):
		open_goal("truck")
		think_once("bus_tired")


# ------------------------------------------------------------ the truck

## Bruce can be asked about a truck once you're tired of the bus (or you've seen it).
func truck_ask_ready() -> bool:
	return (goals.has("truck") or flag("saw_truck")) and truck == "wreck" and not flag("truck_asked")


func on_asked_truck() -> void:
	set_flag("truck_asked")
	open_goal("truck")
	if not flag("saw_truck"):
		map_hint.emit(TRUCK_HINT, "Truck?")


## Where a truck part lies now (moved if you set it down off the cart somewhere).
func part_pos(id: String) -> Vector2:
	return part_spots.get(id, TRUCK_PARTS[id][1])


## Is the hand cart free? (not under the barrel, a part, or a load of logs)
func cart_free() -> bool:
	return barrel != "carried" and cart_part == "" and HomeBase.cart_logs() <= 0


## Do you own the hand cart? (story mode: Bruce sells it)
func has_cart() -> bool:
	return active() and GameState.has_gear(&"hand_cart")


## Is the cart parked on this lake (not pushed, not in the truck)?
func cart_here() -> bool:
	return has_cart() and not cart_held and not cart_in_truck and cart_map == GameState.map_id and cart_spot != Vector2.INF


## A cart just bought (or an old save's) shows up at the bait shop lot.
func ensure_cart() -> void:
	if has_cart() and cart_map == &"" and not cart_in_truck and GameState.at_home():
		cart_map = GameState.map_id
		if cart_spot == Vector2.INF:
			cart_spot = CART_HOME
		changed.emit()


## Where the cart's grip is when it's parked (tiles): you take it from behind.
func cart_grip() -> Vector2:
	return cart_spot - Vector2.from_angle(cart_yaw) * CART_AHEAD


## What the player's pushing, as Player.carrying: the barrel, a truck part, logs, or
## the empty cart.
func cart_carry_kind() -> String:
	if barrel == "carried":
		return "barrel"
	if cart_part != "":
		return "cart_part"
	if HomeBase.cart_logs() > 0:
		return "logs"
	return "cart"


## Taking the cart's handle / leaving it parked where it stands.
func grab_cart() -> void:
	cart_held = true
	cart_map = GameState.map_id
	changed.emit()


func park_cart(at: Vector2, yaw: float) -> void:
	cart_held = false
	cart_in_truck = false
	cart_map = GameState.map_id
	cart_spot = at
	cart_yaw = yaw
	changed.emit()


## While it's pushed: where it is now (main, every frame; nothing redraws for it).
func cart_moved(at: Vector2, yaw: float) -> void:
	cart_spot = at
	cart_yaw = yaw
	cart_map = GameState.map_id


## The canoe, floating close enough to `at` (tiles) to load the barrel into?
func canoe_by(at: Vector2) -> bool:
	if boat_ref == null or not is_instance_valid(boat_ref) or not GameState.at_home() or canoe_in_bed:
		return false
	if StringName(boat_ref.kind) != &"canoe" or boat_ref.carried or boat_ref.ashore or boat_ref.position.x < -1000.0:
		return false
	return at.distance_to(boat_ref.position / LakeMap.TILE) <= CANOE_LOAD_REACH


## Square-hold by the canoe with the barrel in it: out onto the bank where you stand,
## or straight onto the cart if you've got hold of it.
func barrel_from_canoe(at: Vector2, onto_cart: bool) -> String:
	if barrel != "canoe":
		return ""
	if onto_cart and cart_held and cart_free():
		barrel = "carried"
		changed.emit()
		return "Barrel on the cart"
	_barrel_to_ground(at)
	return "Left for pickup" if barrel == "lot" else "Barrel out"


func _barrel_to_ground(at: Vector2) -> void:
	barrel_spot = at
	if at.distance_to(PICKUP_AT) <= PICKUP_REACH:
		barrel = "lot"
		tick_step("barrel", "move")
	else:
		barrel = "down"
	changed.emit()


## The barrel into the truck bed (off the cart) / back out of it, at home: onto the
## cart if it came out of the truck with it, else onto the ground behind the tailgate.
func barrel_to_bed() -> void:
	barrel = "bed"
	changed.emit()


func barrel_from_bed(tailgate: Vector2, onto_cart: bool) -> String:
	if barrel != "bed":
		return ""
	if not GameState.at_home():
		return "Not here"
	if onto_cart:
		barrel = "carried"
		changed.emit()
		return "Barrel on the cart"
	_barrel_to_ground(tailgate)
	return "Left for pickup" if barrel == "lot" else "Barrel out"


func has_all_parts() -> bool:
	return truck_parts.size() >= TRUCK_PARTS.size()


## Can Joe be asked? (every part found, the truck still in the woods)
func joe_ready() -> bool:
	return flag("saw_truck") and has_all_parts() and truck == "wreck"


## Paying for Joe: he tows it in tonight; it's in the lot the next morning.
func pay_joe() -> bool:
	if truck != "wreck" or not GameState.spend(JOE_PRICE):
		return false
	truck = "towed"
	truck_ready_day = WorldClock.day + 1
	tick_step("truck", "joe")
	changed.emit()
	return true


func truck_runs() -> bool:
	return active() and truck == "ready"


## Is the truck parked on this lake? (where it's drawn, and where you can drive from)
func truck_here() -> bool:
	return truck_runs() and truck_at == GameState.map_id and TRUCK_PARK.has(GameState.map_id)


func truck_spot() -> Vector2:
	if truck_parked.has(String(GameState.map_id)):
		return truck_parked[String(GameState.map_id)][0]
	return TRUCK_PARK[GameState.map_id][0] if TRUCK_PARK.has(GameState.map_id) else Vector2.INF


func truck_yaw() -> float:
	if truck_parked.has(String(GameState.map_id)):
		return float(truck_parked[String(GameState.map_id)][1])
	return float(TRUCK_PARK[GameState.map_id][1]) if TRUCK_PARK.has(GameState.map_id) else 0.0


## Where you left the truck on this lake (tiles, yaw). Driving it keeps this up to date.
func park_truck(tile: Vector2, yaw: float) -> void:
	truck_parked[String(GameState.map_id)] = [tile, yaw]


## Driving off this lake's map at `edge`: the lake that road leads to, or &"" (nowhere you
## know yet). From Turner, the unlocked lake that way; from another lake, back toward Turner.
func truck_route(edge: String) -> StringName:
	if ROUTES.has(GameState.map_id):
		return ROUTES[GameState.map_id].get(edge, &"")
	if GameState.at_home():
		for id in GameState.unlocked_maps:
			if LAKE_DIR.get(StringName(id), "") == edge and TRUCK_PARK.has(StringName(id)):
				return ROUTE_FOR.get(StringName(id), StringName(id))
		return &""
	var dir: String = LAKE_DIR.get(GameState.map_id, "")
	if dir != "" and edge == OPPOSITE[dir]:
		return ROUTE_FOR.get(GameState.map_id, GameState.HOME_MAP)
	return &""


static func is_route(id: StringName) -> bool:
	return ROUTES.has(id)


# ------------------------------------------------------------ the drive (route maps)

## Short labels for the drive's stands and events (Claude may name these). The rest is
## Booker's: ROUTE_TEXT.
const ROUTE_LABELS := {"bait_stand": "Bait stand", "farm_stand": "Farm stand", "hitchhiker": "Talk", "find": "Pick up"}
const ROUTE_TEXT := {
	"hitch_hello": "Hey! I didn't think anyone was going to stop!",
	"hitch_gift": "Going fishing? I got some extra worms in it for ya' if I can hitch a ride.",
	"bait_sign": "Graded Shiners $3 Half Dozen",
	"farm_sign": "Fresh Fruit $2",
	"find_hubcap": "It's from a 1997 Mercury Sable.",
	"flat": "Oh dammit, was that me?! I blew a tire.",
	"flat_fixed": "Finally. Let's go, we're burning daylight!",
	"fog": "Looking pretty foggy. Should be good for the fish.",
	"rain": "Hope I packed my raincoat.",
}
## What can turn up on a drive, how likely, and when: [weight, seasons (empty = any)].
const ROUTE_EVENTS := {
	"bait_stand": [1.0, []], "farm_stand": [1.0, [1, 2]], "hitchhiker": [0.8, []],
	"find": [0.7, []], "flat_tire": [0.5, []],
}
const BAIT_STAND := [&"shiners", 6, 3]     # what the bait stand sells: lure id, how many, $
const FARM_STAND := [&"apples", 2]         # food id, $
const FLAT_MIN := 15.0                     # game minutes changing the tire
const FLAT_SPEED := 0.3                    # share of top speed on a flat

## This drive's events, rolled when you pull onto a route: {"route", "events": [{"kind",
## "slot" (pull-off index, or -1), "done"}], "flat_x" (tile x where the tire blows, or -1),
## "flat" (blown), "fixed", "weather"}. Saved; the kinds from the last drive aren't rolled
## again next time.
var trip := {}
var trip_last: Array = []


## Rolls one or two events for a drive on `route` (pull-offs: how many the map has).
func roll_trip(route: StringName, pulloffs: int, length: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var pool := {}
	for k in ROUTE_EVENTS:
		var seasons: Array = ROUTE_EVENTS[k][1]
		if not seasons.is_empty() and not WorldClock.season in seasons:
			continue
		pool[k] = float(ROUTE_EVENTS[k][0]) * (0.25 if k in trip_last else 1.0)
	var n := 2 if rng.randf() < 0.6 else 1
	var slots: Array = range(pulloffs)
	slots.shuffle()
	var events: Array = []
	var flat_x := -1.0
	for i in n:
		if pool.is_empty():
			break
		var total := 0.0
		for k in pool:
			total += float(pool[k])
		var r := rng.randf() * total
		var pick := ""
		for k in pool:
			r -= float(pool[k])
			if r <= 0.0:
				pick = k
				break
		if pick == "":
			pick = pool.keys()[0]
		pool.erase(pick)
		if pick == "flat_tire":
			flat_x = rng.randf_range(0.25, 0.75) * length
			events.append({"kind": pick, "slot": -1, "done": false})
		elif not slots.is_empty():
			events.append({"kind": pick, "slot": int(slots.pop_back()), "done": false})
	var weather := ""
	if rng.randf() < 0.2:
		weather = "foggy" if rng.randf() < 0.5 or WorldClock.season == 3 else "rain"
	trip = {"route": String(route), "events": events, "flat_x": flat_x, "flat": false, "fixed": false, "weather": weather}
	trip_last = events.map(func(e): return e.kind)
	changed.emit()


## Where a pull-off's stand (or hitchhiker, or find) stands: off the road on its side.
static func route_stand_at(sp: Dictionary) -> Vector2:
	var yaw: float = sp.args[0] if sp.args.size() > 0 else 0.0
	var side: float = sp.args[1] if sp.args.size() > 1 else 1.0
	return sp.pos + Vector2.from_angle(yaw).orthogonal() * side * -1.6

## The trip's event at pull-off `slot` that's still there ({} if none).
func trip_event_at(slot: int) -> Dictionary:
	for e in trip.get("events", []):
		if int(e.slot) == slot and not bool(e.done):
			return e
	return {}


func trip_has(kind: String) -> bool:
	for e in trip.get("events", []):
		if e.kind == kind:
			return true
	return false


## The road you come in on at `dest`, driving from `from`.
static func truck_gate_in(from: StringName, dest: StringName) -> String:
	if dest == GameState.HOME_MAP:
		return LAKE_DIR.get(from, "")
	var dir: String = LAKE_DIR.get(dest, "")
	return OPPOSITE[dir] if dir != "" else ""


## Driving off: the truck (and anything in its bed) goes with you.
func drove_to(map_id: StringName) -> void:
	truck_at = map_id
	changed.emit()


func _found_truck() -> void:
	if flag("saw_truck"):
		return
	set_flag("saw_truck")
	open_goal("truck")
	tick_step("truck", "find")
	_pin_parts()


## Pencils a pin for each part not found yet (once; older saves get theirs from poll()).
func _pin_parts() -> void:
	if flag("part_pins"):
		return
	set_flag("part_pins")
	for id in PART_HINTS:
		if not id in truck_parts:
			map_hint.emit(PART_HINTS[id][1], TRUCK_PARTS[id][0] + "?")


func _truck_tick() -> void:
	if truck == "towed" and (WorldClock.day > truck_ready_day or (WorldClock.day == truck_ready_day and WorldClock.minutes >= JOE_READY_MIN)):
		truck = "ready"
		truck_at = GameState.HOME_MAP
		finish_goal("truck")
		think_once("truck_ready")
		changed.emit()


# ------------------------------------------------------------ the trailer and the jon boat

func _tow_tick() -> void:
	if trailer == "" and not goals.has("trailer") and truck_runs() and GameState.cash >= JON_PRICE:
		open_goal("trailer")
		think_once("trailer_want")
	if trailer == "welding" and (WorldClock.day > trailer_ready_day or (WorldClock.day == trailer_ready_day and WorldClock.minutes >= JOE_READY_MIN)):
		trailer = "ready"
		trailer_hitched = false
		trailer_map = GameState.HOME_MAP
		trailer_spot = TRAILER_HOME
		trailer_heading = 0.0
		think_once("trailer_ready")
		changed.emit()


func trailer_ask_ready() -> bool:
	return goal_open("trailer") and not flag("trailer_asked")


func on_asked_trailer() -> void:
	set_flag("trailer_asked")
	for id in TRAILER_PARTS:
		if not id in trailer_parts:
			map_hint.emit(TRAILER_PARTS[id][3], TRAILER_PARTS[id][0] + "?")


func weld_ready() -> bool:
	return flag("trailer_asked") and trailer == "" and trailer_parts.size() >= TRAILER_PARTS.size()


func pay_weld() -> bool:
	if not weld_ready() or not GameState.spend(WELD_PRICE):
		return false
	trailer = "welding"
	trailer_ready_day = WorldClock.day + 1
	tick_step("trailer", "weld")
	changed.emit()
	return true


func trailer_here() -> bool:
	if not active() or trailer != "ready":
		return false
	return truck_here() if trailer_hitched else trailer_map == GameState.map_id


func towing() -> bool:
	return trailer == "ready" and trailer_hitched


## The ball on the truck's bumper, the trailer's tongue and its axle (tiles).
func ball_spot() -> Vector2:
	return truck_spot() - Vector2.from_angle(-truck_yaw()) * (Truck.HITCH_BACK / LakeMap.TILE)


func tongue_spot() -> Vector2:
	return ball_spot() if trailer_hitched else trailer_spot


func axle_spot() -> Vector2:
	return tongue_spot() - Vector2.from_angle(trailer_heading) * (Truck.TRAILER_LEN / LakeMap.TILE)


func can_hitch() -> bool:
	return trailer_here() and not trailer_hitched and truck_here() and ball_spot().distance_to(trailer_spot) <= HITCH_SNAP \
			and absf(angle_difference(-truck_yaw(), trailer_heading)) < Truck.JACKKNIFE


func hitch() -> void:
	trailer_hitched = true
	changed.emit()


func unhitch() -> void:
	trailer_spot = ball_spot()
	trailer_map = GameState.map_id
	trailer_hitched = false
	changed.emit()


## Harry loads the boat onto your trailer.
func buy_jon() -> bool:
	if jon != "" or not trailer_here() or not GameState.spend(JON_PRICE):
		return false
	jon = "trailer"
	tick_step("trailer", "boat")
	changed.emit()
	return true


## Is the used bass boat still out front of Harry's?
func bass_for_sale() -> bool:
	return active() and flag("herring_run") and hull != &"bass"


func bass_price() -> int:
	return BASS_PRICE - (BASS_TRADE if jon != "" else 0)


## Harry's got you and the trailer there, with nothing left in the water?
func can_buy_bass() -> bool:
	return bass_for_sale() and at_gwam() and trailer_here() and towing() and jon != "water"


func buy_bass() -> bool:
	if not can_buy_bass() or not GameState.spend(bass_price()):
		return false
	hull = &"bass"
	jon = "trailer"
	prop = ""
	if goal_open("trailer"):
		tick_step("trailer", "boat")
	tick_step("bassboat", "ask")
	tick_step("bassboat", "buy")
	changed.emit()
	return true


## Your boat ran onto a rock. Returns a line for the HUD.
func on_rock(hard: bool) -> String:
	if active() and GameState.map_id == LONG_POND:
		set_flag("lp_found")   # (something to ask Ralph about: survey_ask_ready)
	if not active() or hull != &"bass":
		return ""
	if not hard:
		think_once("rock_scrape")
		return "Scraped a rock"
	if prop == "sheared":
		return "Hit a rock"
	prop = "sheared" if prop == "bent" else "bent"
	think_once("prop_gone" if prop == "sheared" else "prop_bent")
	changed.emit()
	return "The prop's gone" if prop == "sheared" else "Hit a rock: bent prop"


## Is your boat at this lake (on its trailer, or in the water) for a shop to work on?
func boat_at_shop() -> bool:
	return (jon == "trailer" and trailer_here()) or jon_here()


func fix_prop() -> bool:
	if prop == "" or not boat_at_shop() or not GameState.spend(PROP_PRICE):
		return false
	prop = ""
	changed.emit()
	return true


## Is your own boat in the water here?
func jon_here() -> bool:
	return active() and jon == "water" and jon_map == GameState.map_id


func fine_here() -> int:
	return int(fines.get(String(GameState.map_id), 0)) if active() else 0


func pay_fine() -> bool:
	if fine_here() <= 0 or not GameState.spend(fine_here()):
		return false
	fines.erase(String(GameState.map_id))
	changed.emit()
	return true


static func _abs_min() -> float:
	return WorldClock.day * 1440.0 + WorldClock.minutes


func on_parked() -> void:
	parked_min = _abs_min()


func on_drove_off() -> void:
	parked_min = -1.0
	if ticket:
		ticket = false
		changed.emit()


## The environmental police come by a truck left on the ramp or badly parked in its lot.
## Returns a line for the HUD when you find the ticket on the windshield ("" otherwise).
func ticket_tick(map: LakeMap) -> String:
	if ticket and player_tile.distance_to(truck_spot()) < 2.6:
		if not flag("ticket_seen_%d" % int(parked_min)):
			flags["ticket_seen_%d" % int(parked_min)] = true
			_say("ticket")
			return "Parking ticket: $%d" % fine_here() if fine_here() > 0 else ""
		return ""
	if parked_min < 0.0 or ticket or GameState.at_home() or is_route(GameState.map_id) or not truck_here():
		return ""
	var h := WorldClock.hour()
	if lot_shut() and RampLot.in_gated_lot(map, truck_spot()):   # (still in there when the gates shut)
		ticket = true
		fines[String(GameState.map_id)] = fine_here() + int(FINE.lot)
		changed.emit()
		return "The ramp lot's closed for the night"
	if h < TICKET_HOURS.x or h > TICKET_HOURS.y or player_tile.distance_to(truck_spot()) < TICKET_AWAY:
		return ""
	if _abs_min() - parked_min < float(TICKET_WAIT.ramp):
		return ""
	var how := RampLot.verdict(map, truck_spot(), -truck_yaw(), axle_spot() if towing() else Vector2.INF)
	if how == "" or _abs_min() - parked_min < float(TICKET_WAIT[how]):
		return ""
	ticket = true
	fines[String(GameState.map_id)] = fine_here() + int(FINE[how])
	changed.emit()
	return ""


func on_asked_boat() -> void:
	if not rumors.has("canoe"):
		lead_day = WorldClock.day
	if goal_open("boat"):
		finish_goal("boat")
	hear_rumor("canoe")
	open_goal("canoe")
	if not flag("canoe_found"):
		map_hint.emit(CANOE_HINT, "Canoe?")   # (where he thinks he saw it: close, not exact)


func _found_canoe() -> void:
	if flag("canoe_found"):
		return
	set_flag("canoe_found")
	canoe_spot = CANOE_AT * LakeMap.TILE
	canoe_ashore = true
	if rumors.has("canoe"):
		rumors.canoe.state = "confirmed"
	if goal_open("boat"):
		finish_goal("boat")
	finish_goal("canoe")
	_added("Goals", "canoe", true)


func _process(dt: float) -> void:
	_poll_t -= dt
	if _poll_t > 0.0:
		return
	_poll_t = 0.5
	poll()


## Checks what can be seen in the world: a tent up, a fire lit, the axe, the dam.
## Returns a thought to show ("" for none).
## The old ramp by Hathaway Brook, found by getting near it: it goes on the map.
var old_ramp_at := Vector2.INF       # set by main from the map's spots
func _longpond_poll() -> String:
	if old_ramp_at != Vector2.INF and not flag("old_ramp") and player_tile != Vector2.INF and player_tile.distance_to(old_ramp_at) < 5.0:
		set_flag("old_ramp")
		think_once("old_ramp")
		map_hint.emit(old_ramp_at, "Old ramp")
	if not flag("lp_found") and player_tile != Vector2.INF:
		for c in clam_beds:
			if player_tile.distance_to(c) < CLAM_SEEN:
				set_flag("lp_found")
				think_once("clams")
				break
	return ""


# ------------------------------------------------------------ the survey (Long Pond's quest)

## The rocks and clam beds on the map just loaded (main).
func read_survey(map: LakeMap) -> void:
	lake_rocks.clear()
	clam_beds.clear()
	for sp in map.spots:
		if String(sp.kind) == "lake_rock":
			lake_rocks.append([sp.pos, float(sp.args[0]) * 0.5])
		elif String(sp.kind) == "clam_bed":
			clam_beds.append(sp.pos)


func survey_ask_ready() -> bool:
	return active() and GameState.map_id == LONG_POND and flag("lp_found") and not goals.has("survey")


## Taking the job: the environmental police let your ticket here go.
func on_asked_survey() -> void:
	open_goal("survey")
	if fine_here() > 0:
		fines.erase(String(GameState.map_id))
	changed.emit()


func is_acre(i: int) -> bool:
	return (lake_rocks[i][0] as Vector2).distance_to(ACRE_AT) < 0.5


## What Square does in the boat (tiles, px/s): mark the nearest rock not yet on the chart.
func boat_nearest(at: Vector2, speed: float) -> Dictionary:
	if at_gwam() and goal_open("plants") and absf(speed) <= MARK_SPEED:
		var pick := ""
		var pick_d := PLANT_BOAT_REACH
		for id in PLANT_PATCHES:
			var d := at.distance_to(PLANT_PATCHES[id])
			if not id in plants_dug and d <= pick_d:
				pick_d = d
				pick = id
		if pick != "":
			return {"kind": "plant_dig", "id": pick, "label": "Dig plants" if GameState.has_gear(&"shovel") else "Water plants", "pos": PLANT_PATCHES[pick]}
	if not goal_open("survey") or GameState.map_id != LONG_POND or absf(speed) > MARK_SPEED:
		return {}
	var best := -1
	var best_d := INF
	for i in lake_rocks.size():
		var d := at.distance_to(lake_rocks[i][0]) - float(lake_rocks[i][1])
		if not i in rocks_marked and d < best_d and d <= (ACRE_REACH if is_acre(i) else ROCK_REACH):
			best_d = d
			best = i
	return {} if best < 0 else {"kind": "rock_mark", "id": str(best), "label": "Mark rock", "pos": lake_rocks[best][0]}


func _longpond_nearest(at: Vector2) -> Dictionary:
	var best := {}
	var best_d := CLAM_REACH
	for i in clam_beds.size():
		var d := at.distance_to(clam_beds[i])
		if d > best_d:
			continue
		if goal_open("survey") and not i in clams_mapped:
			best = {"kind": "clam_map", "id": str(i), "label": "Rake up clams", "pos": clam_beds[i]}
		elif goal_open("shells") and not i in shells_dug and shells_dug.size() < SHELL_PAILS:
			best = {"kind": "shell_dig", "id": str(i), "label": "Fill a pail with shells", "pos": clam_beds[i]}
		else:
			continue
		best_d = d
	return best


func _survey_act(t: Dictionary) -> String:
	var i := int(t.id)
	match String(t.kind):
		"rock_mark":
			if i in rocks_marked:
				return ""
			for k in lake_rocks.size():
				if not k in rocks_marked and (k == i or (not is_acre(k) and (lake_rocks[k][0] as Vector2).distance_to(lake_rocks[i][0]) < ROCK_NEAR)):
					rocks_marked.append(k)
			map_hint.emit(lake_rocks[i][0], "Rock %d" % (i + 1))
			if is_acre(i):
				think_once("acre_rock")
			if rocks_marked.size() >= lake_rocks.size():
				tick_step("survey", "rocks")
			_survey_check()
			return "Rocks %d/%d" % [rocks_marked.size(), lake_rocks.size()]
		"clam_map":
			if i in clams_mapped:
				return ""
			if not GameState.wearing(&"waders"):
				return "Need waders on"
			if WorldClock.season == 3:
				return "Water's frozen"
			clams_mapped.append(i)
			WorldClock.advance(CLAM_MIN)
			Camp.acted.emit("pickup")
			map_hint.emit(clam_beds[i], "Clams %d" % (i + 1))
			if clams_mapped.size() >= clam_beds.size():
				tick_step("survey", "clams")
			_survey_check()
			return "Clam beds %d/%d" % [clams_mapped.size(), clam_beds.size()]
	return ""


func _survey_check() -> void:
	if survey_ready():
		think_once("survey_all")
	changed.emit()


## Everything's on the chart, and Ralph hasn't seen it yet.
func survey_ready() -> bool:
	return goal_open("survey") and not lake_rocks.is_empty() \
			and rocks_marked.size() >= lake_rocks.size() and clams_mapped.size() >= clam_beds.size()


## Ralph points you at a rock and a clam bed you've missed, once a day. Which of his lines:
## "survey_hint", "survey_wait", or "survey_acre" when Acre Rock is the only rock left.
func survey_hint() -> String:
	var acre := false
	var rock := -1
	for i in lake_rocks.size():
		if not i in rocks_marked:
			if is_acre(i):
				acre = true
			elif rock < 0:
				rock = i
	var bed := -1
	for i in clam_beds.size():
		if not i in clams_mapped and bed < 0:
			bed = i
	if rock < 0 and bed < 0:
		return "survey_acre" if acre else ""
	if survey_hint_day == WorldClock.day:
		return "survey_acre" if rock < 0 and acre else "survey_wait"
	survey_hint_day = WorldClock.day
	if rock >= 0:
		map_hint.emit(lake_rocks[rock][0], "Rock %d" % (rock + 1))
	if bed >= 0:
		map_hint.emit(clam_beds[bed], "Clams %d" % (bed + 1))
	return "survey_hint"


func on_survey_shown() -> void:
	if not survey_ready():
		return
	GameState.add_cash(SURVEY_PAY)
	tick_step("survey", "ralph")
	set_flag("charted")


## The rocks are buoyed and the lake's charted: Long Pond's quest is done.
func charted_here() -> bool:
	return active() and GameState.map_id == LONG_POND and flag("charted")


## The next Milton rung Ralph can tell ("" if nothing's new).
func milton_next() -> String:
	if not charted_here() or flag("milton_caught"):
		return ""
	if not rumors.has("milton1"):
		return "milton1"
	return "milton2" if flag("lp_pickerel") and not rumors.has("milton2") else ""


func tell_milton(r: String) -> void:
	hear_rumor(r)
	if r == "milton2":
		map_hint.emit(MILTON_AT, "?")


## Milton bites once you've heard both of Ralph's rungs, early in the morning.
func milton_can_bite() -> bool:
	var h := WorldClock.hour()
	return charted_here() and rumors.has("milton2") and h >= MILTON_HOURS.x and h <= MILTON_HOURS.y


func on_milton() -> void:
	if flag("milton_caught"):
		return
	set_flag("milton_caught")
	add_find("milton")
	for r in MILTON_RUNGS:
		if rumors.has(r):
			rumors[r].state = "confirmed"
	changed.emit()


# ------------------------------------------------------------ clam shells (treatment 2)

## The water tip this lake's local has for you ("" if you've had it).
func local_tip() -> String:
	var id := "lp_shells" if GameState.map_id == LONG_POND else "gwam_water"
	return id if active() and not tips.has(id) else ""


func _shell_act(t: Dictionary) -> String:
	if WorldClock.season == 3:
		return "Water's frozen"
	match String(t.kind):
		"shell_dig":
			var i := int(t.id)
			if i in shells_dug or shells_dug.size() >= SHELL_PAILS:
				return ""
			shells_dug.append(i)
			pails += 1
			if tips.has("lp_shells") and tips.lp_shells.state == "heard":
				tips.lp_shells.state = "got"
			WorldClock.advance(SHELL_MIN)
			Camp.drain(4.0)
			Camp.acted.emit("pickup")
			think_once("shells_dig")
			if shells_dug.size() >= SHELL_PAILS:
				tick_step("shells", "dig")
			changed.emit()
			return "Pails %d/%d" % [shells_dug.size(), SHELL_PAILS]
		"shell_spread":
			var id := String(t.id)
			if shell_beds.has(id) or pails <= 0:
				return ""
			pails -= 1
			shell_beds[id] = WorldClock.day
			WorldClock.advance(SHELL_MIN)
			Camp.drain(4.0)
			if shell_beds.size() >= SHELL_BEDS.size():
				tick_step("shells", "spread")
				think_once("shells_spread")
			changed.emit()
			return "Spread %d/%d" % [shell_beds.size(), SHELL_BEDS.size()]
	return ""


## At home: pin where the shells go the first time you bring some back, and count the
## treatment once the last of them has had its days (the pond not frozen).
func _shells_tick() -> void:
	if not goal_open("shells"):
		return
	if pails > 0 and not flag("shell_pins"):
		set_flag("shell_pins")
		for id in SHELL_BEDS:
			map_hint.emit(SHELL_BEDS[id], "Shells %d" % (SHELL_BEDS.keys().find(id) + 1))
	if shells_settled or shell_beds.size() < SHELL_BEDS.size() or WorldClock.season == 3:
		return
	var last := 0
	for id in shell_beds:
		last = maxi(last, int(shell_beds[id]))
	if WorldClock.day - last >= SHELL_DAYS:
		shells_settled = true
		treatments += 1
		if tips.has("lp_shells"):
			tips.lp_shells.state = "applied"
		tick_step("shells", "settle")
		finish_goal("shells")
		think_once("shells_done")
		changed.emit()


func poll() -> String:
	if not active() or goals.is_empty():
		return ""
	_tow_tick()
	if at_gwam():
		return _gwam_poll()
	if GameState.map_id == LONG_POND:
		return _longpond_poll()
	if GameState.map_id == ONOTA:
		return _onota_poll()
	if not GameState.at_home():
		return ""   # (every spot below is on Turner Pond)
	_camp_time()
	if goal_open("camp"):
		if Camp.has_camp():
			tick_step("camp", "tent")
		if HomeBase.fire_lit():
			tick_step("camp", "fire")
	if HomeBase.has_axe and not goal_done("axe"):
		finish_goal("axe")
	if not flag("canoe_found") and player_tile != Vector2.INF and player_tile.distance_to(CANOE_AT) < 2.5:
		_found_canoe()
	if player_tile != Vector2.INF:
		for id in PLACES:
			if not id in thoughts_had and player_tile.distance_to(PLACES[id][0]) < float(PLACES[id][1]):
				think_once(id)
	if not found.has("jeep") and player_tile != Vector2.INF and player_tile.distance_to(JEEP_AT) < JEEP_SEEN:
		add_find("jeep")
	if barrel == "buried" and not flag("barrel_found") and player_tile != Vector2.INF and player_tile.distance_to(BARREL_AT) < BARREL_SEEN:
		set_flag("barrel_found")
		open_goal("barrel")
	_pickup_day()
	ensure_cart()
	_plants_tick()
	_shells_tick()
	_truck_tick()
	if flag("saw_truck") and truck == "wreck" and not flag("part_pins"):
		_pin_parts()
	if player_tile != Vector2.INF and player_tile.distance_to(DAM_AT) < THOUGHT_REACH:
		if goal_open("dam"):
			tick_step("dam", "look")
		if not "dam" in thoughts_had:
			thoughts_had.append("dam")
			return LINES.dam
	return ""


# ------------------------------------------------------------ the dam and the barrel

## The nearest story thing to do at a point (tiles), for the Square prompt, as
## HomeBase.nearest: {kind, id, label, pos} or {}.
func nearest(at: Vector2) -> Dictionary:
	var t := _nearest_here(at)
	return t if not t.is_empty() else _ice_nearest(at)


func _nearest_here(at: Vector2) -> Dictionary:
	if at_gwam():
		return _gwam_nearest(at)
	if active() and GameState.map_id == LONG_POND:
		return _longpond_nearest(at)
	if active() and GameState.map_id == ONOTA:
		return _onota_nearest(at)
	if not active() or not GameState.at_home():
		return {}
	var best := {"d": INF}   # (filled in place: a lambda can't reassign the locals it sees)
	var consider := func(kind: String, id: String, label: String, pos: Vector2, reach: float) -> void:
		var d := at.distance_to(pos)
		if d <= reach and d < float(best.d):
			best.merge({"d": d, "kind": kind, "id": id, "label": label, "pos": pos}, true)
	if not flag("dam_flowing"):
		for j in DAM_JUNK:
			if not j[0] in dam_junk_taken:
				consider.call("dam_junk", j[0], "Pick up", j[2], DAM_REACH)
		if not flag("dam_tree") and HomeBase.has_axe:
			consider.call("dam_tree", "", "Chop tree", DAM_TREE, DAM_REACH)
		consider.call("dam_log", "", "Pry log" if GameState.has_gear(&"pry_bar") else "Wedged log", DAM_LOG, DAM_REACH)
	for id in LOOKS:
		var lk: Dictionary = LOOKS[id]
		if not lk.has("map") and not (lk.get("once", false) and id in taken):
			consider.call("look", id, LOOK_LABELS[lk.kind], lk.pos, float(LOOK_REACH_OF.get(id, LOOK_REACH)))
	if truck == "wreck":
		consider.call("truck_look", "", "Look", TRUCK_WRECK_AT, TRUCK_REACH)
		if flag("saw_truck"):
			for id in TRUCK_PARTS:
				if not id in truck_parts and id != cart_part:
					var lbl := "Pick up"
					if id in TRUCK_HEAVY:
						lbl = _cart_label()
					consider.call("truck_part", id, lbl, part_pos(id), PART_REACH)
	if flag("trailer_asked") and trailer == "":
		for id in TRAILER_PARTS:
			if not id in trailer_parts:
				consider.call("trailer_part", id, "Pick up", TRAILER_PARTS[id][1], PART_REACH)
	if goal_open("plants") and cuttings > 0:
		for id in PLANT_BEDS:
			if not beds.has(id):
				consider.call("plant_set", id, "Plant", PLANT_BEDS[id], PLANT_REACH)
	if goal_open("shells") and pails > 0:
		for id in SHELL_BEDS:
			if not shell_beds.has(id):
				consider.call("shell_spread", id, "Spread shells", SHELL_BEDS[id], PLANT_REACH)
	match barrel:
		"buried":
			if flag("barrel_found"):
				consider.call("barrel_dig", "", "Dig out" if GameState.has_gear(&"shovel") else "Buried barrel", BARREL_AT, 1.6)
		"dug":
			consider.call("barrel_wrap", "", "Contain" if GameState.has_gear(&"spill_kit") else "Leaking barrel", BARREL_AT, 1.6)
		"wrapped", "down":
			if not cart_held and canoe_by(barrel_pos()):
				consider.call("barrel_canoe", "", "Into canoe", barrel_pos(), 1.6)
			else:
				consider.call("barrel_load", "", _cart_label(), barrel_pos(), 1.6)
	if not best.has("kind"):
		return {}
	best.erase("d")
	return best


func barrel_pos() -> Vector2:
	return barrel_spot if barrel_spot != Vector2.INF else BARREL_AT


## Something too heavy to carry: "Load cart" with hold of it, else what's missing.
func _cart_label() -> String:
	if cart_held:
		return "Load cart"
	return "Bring the cart" if has_cart() else "Too heavy"


## Is the dam jam's last piece ready to come out? (the tree and the junk first)
func dam_ready() -> bool:
	return flag("dam_tree") and dam_junk_taken.size() >= DAM_JUNK.size()


## Does it. Returns a short line for the HUD.
func act(t: Dictionary) -> String:
	match String(t.kind):
		"dam_junk":
			if HomeBase.haul.size() >= HomeBase.haul_max():
				return "Haul full"
			var kind := "junk"
			for j in DAM_JUNK:
				if j[0] == t.id:
					kind = j[1]
			HomeBase.haul.append({"id": String(t.id), "kind": kind})
			dam_junk_taken.append(String(t.id))
			Camp.acted.emit("pickup")
			HomeBase.changed.emit()
			if dam_junk_taken.size() >= DAM_JUNK.size():
				tick_step("dam", "junk")
			changed.emit()
			return "Junk %d/%d" % [HomeBase.haul.size(), HomeBase.haul_max()]
		"dam_tree":
			set_flag("dam_tree")
			HomeBase._drop("log", DAM_TREE + Vector2(-1.2, -0.6))
			HomeBase._drop("log", DAM_TREE + Vector2(-0.8, -1.0))
			HomeBase.add("sticks", 3)
			WorldClock.advance(HomeBase.CHOP_MIN)
			Camp.drain(6.0)
			HomeBase.world_changed.emit()
			tick_step("dam", "tree")
			return "Tree cut"
		"dam_log":
			if not GameState.has_gear(&"pry_bar"):
				return "Need a pry bar"
			if not dam_ready():
				return "Clear the rest first"
			set_flag("dam_flowing")
			HomeBase._drop("log", DAM_LOG + Vector2(1.0, -0.8))
			WorldClock.advance(60.0)
			Camp.drain(10.0)
			HomeBase.world_changed.emit()
			HomeBase.water_changed.emit()
			tick_step("dam", "log")
			finish_goal("dam")
			return "The water's moving"
		"barrel_dig":
			if not GameState.has_gear(&"shovel"):
				return "Need a shovel"
			barrel = "dug"
			WorldClock.advance(45.0)
			Camp.drain(8.0)
			tick_step("barrel", "dig")
			changed.emit()
			return "Dug out"
		"barrel_wrap":
			if not GameState.has_gear(&"spill_kit"):
				return "Need a spill kit"
			barrel = "wrapped"
			tick_step("barrel", "wrap")
			changed.emit()
			return "Contained"
		"look":
			return look(String(t.id))
		"truck_look":
			_found_truck()
			_say("truck")
			Camp.acted.emit("pickup")
			changed.emit()
			return "Old truck"
		"truck_part":
			var id := String(t.id)
			if id in truck_parts or not TRUCK_PARTS.has(id):
				return ""
			if id in TRUCK_HEAVY:
				if not cart_held:
					return "Bring the hand cart" if has_cart() else "Need a hand cart"
				if not cart_free():
					return "Cart's full"
				cart_part = id
				changed.emit()
				return "%s on the cart" % TRUCK_PARTS[id][0]
			truck_parts.append(id)
			Camp.acted.emit("pickup")
			if has_all_parts():
				tick_step("truck", "parts")
				think_once("truck_parts")
			changed.emit()
			return "%s %d/%d" % [TRUCK_PARTS[id][0], truck_parts.size(), TRUCK_PARTS.size()]
		"trailer_part":
			var pid := String(t.id)
			if pid in trailer_parts:
				return ""
			trailer_parts.append(pid)
			Camp.acted.emit("pickup")
			if trailer_parts.size() >= TRAILER_PARTS.size():
				tick_step("trailer", "parts")
				think_once("trailer_parts")
			changed.emit()
			return "%s %d/%d" % [TRAILER_PARTS[pid][0], trailer_parts.size(), TRAILER_PARTS.size()]
		"barrel_load":
			if not cart_held:
				return "Bring the hand cart" if has_cart() else "Need a hand cart"
			if not cart_free():
				return "Cart's full"
			barrel = "carried"
			changed.emit()
			return "On the cart"
		"barrel_canoe":
			if not canoe_by(barrel_pos()):
				return "Bring the canoe closer"
			barrel = "canoe"
			WorldClock.advance(10.0)
			Camp.drain(4.0)
			changed.emit()
			return "Barrel in the canoe"
		"ladder_junk", "ladder_bin", "ladder_plank", "ladder_baffle", "ladder_grate":
			return _ladder_act(t)
		"plant_dig", "plant_set":
			return _plant_act(t)
		"rock_mark", "clam_map":
			return _survey_act(t)
		"shell_dig", "shell_spread":
			return _shell_act(t)
		"gate_junk", "gate_wheel", "gate_open":
			return _gate_act(t)
		"ice_drill":
			return _ice_act(t)
	return ""


# ------------------------------------------------------------ water plants (treatment 1)

func _plant_act(t: Dictionary) -> String:
	var id := String(t.id)
	if WorldClock.season == 3:
		return "Water's frozen"
	match String(t.kind):
		"plant_dig":
			if id in plants_dug:
				return ""
			if not GameState.has_gear(&"shovel"):
				return "Need a shovel"
			plants_dug.append(id)
			cuttings += 1
			if tips.has("gwam_water") and tips.gwam_water.state == "heard":
				tips.gwam_water.state = "got"
			WorldClock.advance(PLANT_DIG_MIN)
			Camp.drain(4.0)
			Camp.acted.emit("pickup")
			think_once("plants_dig")
			if plants_dug.size() >= PLANT_PATCHES.size():
				tick_step("plants", "dig")
			changed.emit()
			return "Plants %d/%d" % [plants_dug.size(), PLANT_PATCHES.size()]
		"plant_set":
			if beds.has(id) or cuttings <= 0:
				return ""
			cuttings -= 1
			beds[id] = WorldClock.day
			map_unhint.emit("Plant %d" % (PLANT_BEDS.keys().find(id) + 1))
			WorldClock.advance(PLANT_SET_MIN)
			Camp.drain(3.0)
			Camp.acted.emit("pickup")
			if beds.size() >= PLANT_BEDS.size():
				tick_step("plants", "plant")
				think_once("plants_planted")
			changed.emit()
			return "Planted %d/%d" % [beds.size(), PLANT_BEDS.size()]
	return ""


## How far a bed's plants have grown in, 0..1 (1 once they've rooted).
func bed_growth(id: String) -> float:
	if plants_rooted:
		return 1.0
	if not beds.has(id):
		return 0.0
	return clampf(float(WorldClock.day - int(beds[id])) / float(ROOT_DAYS), 0.0, 1.0)


## The Turner beds still to plant while you're carrying plants: [[tile, pin label], ...].
## Each bed has its own label: the map keeps one hint pin per label.
func bed_pins() -> Array:
	var out: Array = []
	if not active() or not goal_open("plants") or cuttings <= 0:
		return out
	var k := 0
	for id in PLANT_BEDS:
		k += 1
		if not beds.has(id):
			out.append([PLANT_BEDS[id], "Plant %d" % k])
	return out


## Where an unplanted bed waits for its plant (StoryProps draws the muck there) once
## you've started gathering.
func bed_marked(id: String) -> bool:
	return active() and goal_open("plants") and not beds.has(id) and (cuttings > 0 or not plants_dug.is_empty())


## At home: pin the beds the first time you bring plants back, and root the plants once
## the last bed has had its days (the pond not frozen).
func _plants_tick() -> void:
	if not goal_open("plants"):
		return
	if cuttings > 0 and not flag("bed_pins2"):
		set_flag("bed_pins2")   # (once, for the toast; main.gd re-adds them on every load, bed_pins())
		map_unhint.emit("Plant")   # (an older build's single pin)
		for p in bed_pins():
			map_hint.emit(p[0], p[1])
	if not beds.is_empty() and not plants_rooted and _grow_day != WorldClock.day:
		_grow_day = WorldClock.day
		changed.emit()   # (the beds fill in a little each day: StoryProps redraws them)
	if plants_rooted or beds.size() < PLANT_BEDS.size() or WorldClock.season == 3:
		return
	var last := 0
	for id in beds:
		last = maxi(last, int(beds[id]))
	if WorldClock.day - last >= ROOT_DAYS:
		plants_rooted = true
		treatments += 1
		if tips.has("gwam_water"):
			tips.gwam_water.state = "applied"
		tick_step("plants", "root")
		finish_goal("plants")
		think_once("plants_rooted")
		changed.emit()


## Reading, searching or picking something up (LOOKS). Returns a line for the HUD.
func look(id: String) -> String:
	var lk: Dictionary = LOOKS.get(id, {})
	if lk.is_empty():
		return ""
	if lk.get("once", false):
		if id in taken:
			return ""
		taken.append(id)
	var said := ""
	if lk.has("find"):
		var f: String = lk.find
		if not found.has(f):
			add_find(f)
			said = String(FINDS[f].label)
		_say(String(lk.get("think", f)))
	elif lk.has("think"):
		_say(String(lk.think))
	if lk.has("flag"):
		set_flag(String(lk.flag))
	if lk.has("lure"):
		GameState.tackle[lk.lure] = GameState.lure_count(lk.lure) + 1
		GameState.equipment_changed.emit()
		said = "%s +1" % DB.lure(lk.lure).display_name
	if lk.has("sell"):
		old_finds[lk.sell] = int(old_finds.get(lk.sell, 0)) + 1
		said = "Old %s" % lk.sell
	match id:
		"bass_boat":
			open_goal("bassboat")
		"research_sign":
			open_goal("hoax")
			tick_step("hoax", "sign")
		"hoax_proof":
			if not goals.has("hoax"):
				open_goal("hoax")
			tick_step("hoax", "sign")
			tick_step("hoax", "proof")
	Camp.acted.emit("pickup")
	changed.emit()
	return said


## A thought, if there's a line for it (THOUGHT_TEXT): read again, it shows again.
func _say(id: String) -> void:
	if THOUGHT_TEXT.has(id):
		thought.emit(String(THOUGHT_TEXT[id]))


func old_finds_value() -> int:
	var v := 0
	for k in old_finds:
		v += int(old_finds[k]) * int(SELL_PRICE.get(k, 0))
	return v


## Bruce buys the old plates and bottles.
func sell_old_finds() -> int:
	var v := old_finds_value()
	old_finds.clear()
	if v > 0:
		GameState.add_cash(v)
	changed.emit()
	return v


## Showing Bruce the proof closes the hoax goal.
func on_showed_proof() -> void:
	tick_step("hoax", "bruce")


## Setting the cart down (Square while carrying): at the bait shop lot it waits for the
## hazmat pickup.
## By the canoe (floating alongside) it goes into the canoe instead.
func set_barrel_down(at: Vector2) -> String:
	if cart_part != "":
		return _set_part_down(at)
	if barrel != "carried":
		return ""
	if canoe_by(at):
		barrel = "canoe"
		changed.emit()
		return "Barrel in the canoe"
	_barrel_to_ground(at)
	return "Left for pickup" if barrel == "lot" else "Set down"


## A heavy part off the cart: by the truck it goes in; anywhere else it waits on the ground.
func _set_part_down(at: Vector2) -> String:
	var id := cart_part
	cart_part = ""
	if truck == "wreck" and at.distance_to(TRUCK_WRECK_AT) <= DELIVER_REACH:
		part_spots.erase(id)
		truck_parts.append(id)
		if has_all_parts():
			tick_step("truck", "parts")
			think_once("truck_parts")
		changed.emit()
		return "%s at the truck %d/%d" % [TRUCK_PARTS[id][0], truck_parts.size(), TRUCK_PARTS.size()]
	part_spots[id] = at
	changed.emit()
	return "Set down"


func days_to_pickup() -> int:
	return (PICKUP_EVERY - WorldClock.day % PICKUP_EVERY) % PICKUP_EVERY


func _pickup_day() -> void:
	if barrel == "bed" and truck_at == &"turner_pond" and WorldClock.day % PICKUP_EVERY == 0 and WorldClock.minutes >= 8.0 * 60.0:
		var tp: Array = truck_parked.get("turner_pond", TRUCK_PARK[&"turner_pond"])
		if Vector2(tp[0]).distance_to(PICKUP_AT) <= PICKUP_TRUCK_REACH:
			barrel = "lot"   # (the crew lifts it off the tailgate)
			tick_step("barrel", "move")
	if barrel == "lot" and WorldClock.day % PICKUP_EVERY == 0 and WorldClock.minutes >= 8.0 * 60.0:
		barrel = "gone"
		tick_step("barrel", "pickup")
		finish_goal("barrel")
		HomeBase.water_changed.emit()
		changed.emit()


# ------------------------------------------------------------ the 'Gwam: the herring run

func at_gwam() -> bool:
	return active() and GameState.map_id == GWAM


## The ladder's fixed: the 'Gwam's quest is done (story mode).
func herring_run() -> bool:
	return active() and flag("herring_run")


## Herring in the 'Gwam now: "run" (spring, the adults coming up), "young" (fall, the baby
## herring dropping back out to sea), or "" (none, or the ladder's still choked).
func herring_season() -> String:
	if not herring_run() or GameState.map_id != GWAM:
		return ""
	match WorldClock.season:
		0:
			return "run"
		2:
			return "young"
	return ""


## More and bigger fish all year in the 'Gwam once the ladder runs (FishPopulation).
func gwam_boost() -> bool:
	return herring_run() and GameState.map_id == GWAM


## Can Harry be asked about the ladder? (you've seen it choked, and haven't asked yet)
func ladder_ask_ready() -> bool:
	return at_gwam() and flag("saw_ladder") and not goals.has("herring")


func on_asked_ladder() -> void:
	open_goal("herring")
	map_hint.emit(LADDER_AT, "Ladder")


## Ladder junk pulled out and not in the trash barrel yet.
func ladder_carrying() -> int:
	return ladder_taken.size() - ladder_binned


func _gwam_poll() -> String:
	if player_tile == Vector2.INF:
		return ""
	if not flag("saw_ladder") and player_tile.distance_to(LADDER_AT) < LADDER_SEEN:
		set_flag("saw_ladder")
		think_once("ladder")
	if goal_open("plants") and plants_dug.size() < PLANT_PATCHES.size() and not flag("plants_north_pin"):
		set_flag("plants_north_pin")
		map_unhint.emit("Plants")   # (the old pin down by the ramp, from before the patches moved)
		map_hint.emit(PLANT_PATCH_PIN, "Pickerelweed")
	var hs := herring_season()
	if hs != "" and player_tile.distance_to(HERRING_SPOTS[0]) < 9.0:
		think_once("herring_spring" if hs == "run" else "herring_young")
	return ""


func _gwam_nearest(at: Vector2) -> Dictionary:
	var best := {"d": INF}   # (filled in place: a lambda can't reassign the locals it sees)
	var consider := func(kind: String, id: String, label: String, pos: Vector2, reach: float) -> void:
		var d := at.distance_to(pos)
		if d <= reach and d < float(best.d):
			best.merge({"d": d, "kind": kind, "id": id, "label": label, "pos": pos}, true)
	if goal_open("herring"):
		for j in LADDER_JUNK:
			if not j[0] in ladder_taken:
				consider.call("ladder_junk", j[0], "Pull out", j[2], LADDER_REACH)
		if ladder_carrying() > 0:
			consider.call("ladder_bin", "", "Toss junk", BIN_AT, GWAM_REACH)
		if plank == "":
			consider.call("ladder_plank", "", "Take board", PLANK_AT, GWAM_REACH)
		if plank != "fit":
			consider.call("ladder_baffle", "", "Fix baffle" if plank == "carried" else "Broken baffle", BAFFLE_AT, LADDER_REACH)
		if not flag("grate_clear"):
			consider.call("ladder_grate", "", "Clear grate", GRATE_AT, 2.0)
	elif bass_for_sale() and at.distance_to(BASS_AT) < 3.0:
		consider.call("look", "bass_boat", "Look", BASS_AT, LOOK_REACH_OF.bass_boat)
	elif count_ready():
		consider.call("herring_count", "", "Count herring", LADDER_AT, LADDER_REACH)
	if goal_open("plants"):
		for id in PLANT_PATCHES:
			if not id in plants_dug:
				consider.call("plant_dig", id, "Dig plants" if GameState.has_gear(&"shovel") else "Water plants", PLANT_PATCHES[id], PLANT_REACH)
	if not best.has("kind"):
		return {}
	best.erase("d")
	return best


func _ladder_act(t: Dictionary) -> String:
	match String(t.kind):
		"ladder_junk":
			if String(t.id) in ladder_taken:
				return ""
			ladder_taken.append(String(t.id))
			Camp.acted.emit("pickup")
			changed.emit()
			return "Junk %d/%d" % [ladder_taken.size(), LADDER_JUNK.size()]
		"ladder_bin":
			ladder_binned = ladder_taken.size()
			Camp.acted.emit("pickup")
			if ladder_binned >= LADDER_JUNK.size():
				tick_step("herring", "junk")
			changed.emit()
			return "Tossed"
		"ladder_plank":
			plank = "carried"
			Camp.acted.emit("pickup")
			changed.emit()
			return "Old board"
		"ladder_baffle":
			if plank != "carried":
				return "Need a board"
			if not GameState.has_gear(&"pry_bar"):
				return "Need a pry bar"
			plank = "fit"
			WorldClock.advance(40.0)
			Camp.drain(6.0)
			tick_step("herring", "board")
			changed.emit()
			return "Baffle fixed"
		"ladder_grate":
			set_flag("grate_clear")
			WorldClock.advance(45.0)
			Camp.drain(8.0)
			tick_step("herring", "grate")
			changed.emit()
			return "Grate clear"
	return ""


## The year (four seasons) a day falls in, for the once-a-spring herring count.
func _year() -> int:
	return maxi(WorldClock.day - 1, 0) / (WorldClock.DAYS_PER_SEASON * 4)


## Can you do this spring's herring count? (the ladder fixed, spring, not done this year)
func count_ready() -> bool:
	return herring_season() == "run" and count_year != _year()


## The herring count's done (HerringCount): pays by how close you came. Returns the pay.
func on_counted(counted: int, actual: int) -> int:
	count_year = _year()
	var err := absf(float(counted - actual)) / maxf(1.0, float(actual))
	var pay: int = COUNT_PAY[2] if err <= 0.1 else (COUNT_PAY[1] if err <= 0.25 else COUNT_PAY[0])
	GameState.add_cash(pay)
	changed.emit()
	return pay


## The next Grindle rung Harry can tell ("" if nothing's new): the first once the ladder
## runs, the second a day later, the last once you've caught a bowfin in the 'Gwam.
func grindle_next() -> String:
	if not herring_run() or flag("grindle_caught"):
		return ""
	for r in GRINDLE_RUNGS:
		if rumors.has(r):
			continue
		var ready := false
		match r:
			"grindle1":
				ready = true
			"grindle2":
				ready = WorldClock.day > int(rumors.grindle1.day)
			"grindle3":
				ready = flag("gwam_bowfin")
		return r if ready else ""
	return ""


func tell_grindle(r: String) -> void:
	hear_rumor(r)
	if r == "grindle2":
		map_hint.emit(GRINDLE_AT, "?")


## The Grindle bites once you've heard all of Harry's rungs, on evenings (not in winter).
func grindle_can_bite() -> bool:
	if not herring_run() or not rumors.has("grindle3"):
		return false
	var h := WorldClock.hour()
	return WorldClock.season != 3 and h >= GRINDLE_HOURS.x and h <= GRINDLE_HOURS.y


## The Grindle landed (it can still be caught again if you let it go).
func on_grindle() -> void:
	if flag("grindle_caught"):
		return
	set_flag("grindle_caught")
	add_find("grindle")
	for r in GRINDLE_RUNGS:
		if rumors.has(r):
			rumors[r].state = "confirmed"
	changed.emit()


# ------------------------------------------------------------ Onota: the drawdown

func at_onota() -> bool:
	return active() and GameState.map_id == ONOTA


## How a lake's water stands today, for LakeMap.load_from: "" as drawn, "down" while Onota's
## let down, "thin" once it's come back up. The world only changes at a load or a sleep.
func lake_state(map_id: StringName) -> String:
	if not active() or map_id != ONOTA or gate_day < 0 or WorldClock.day <= gate_day:
		return "thin" if active() and map_id == ONOTA and flag("lake_drawn") else ""
	return "down" if WorldClock.day <= gate_day + DRAW_DAYS else "thin"


## Is this lake frozen over? Only Onota freezes, all winter.
func lake_ice(map_id: StringName) -> bool:
	return map_id == ONOTA and WorldClock.season == 3


## The hole at your feet (tiles), or Vector2.INF.
func hole_near(at: Vector2) -> Vector2:
	var best := Vector2.INF
	for h in ice_holes:
		if h.distance_to(at) <= HOLE_REACH and h.distance_to(at) < best.distance_to(at):
			best = h
	return best


## Can you use Wayne's ice shack? (Free Fish: always.)
func shack_open() -> bool:
	return not active() or flag("drawdown_done")


## What there is to do out on the ice: the shack, or a new hole where there's none by you.
func _ice_nearest(at: Vector2) -> Dictionary:
	if ice_map == null:
		return {}
	if shack_open() and at.distance_to(SHACK_AT) <= SHACK_REACH:
		return {"kind": "ice_shack", "id": "", "label": "Fish inside", "pos": SHACK_AT}
	var face: Vector2 = GameState.player_ref.facing if is_instance_valid(GameState.player_ref) else Vector2.DOWN
	var spot := at + face.normalized() * 0.45
	if not GameState.has_gear(&"ice_auger") or not hole_ok(at) or not hole_ok(spot):
		return {}
	return {"kind": "ice_drill", "id": "", "label": "Drill hole", "pos": spot}


func hole_ok(at: Vector2) -> bool:
	if ice_map == null or not ice_map.on_ice(at * LakeMap.TILE) or ice_map.depth_at(at * LakeMap.TILE) < HOLE_MIN_M or at.distance_to(SHACK_AT) < 1.2:
		return false
	for h in ice_holes:
		if h.distance_to(at) < HOLE_GAP:
			return false
	return true


func _ice_act(t: Dictionary) -> String:
	ice_holes.append(t.pos)
	WorldClock.advance(8.0)
	Camp.drain(3.0)
	think_once("first_hole")
	changed.emit()
	return ""


## Main, once the map's loaded.
func read_lake(map: LakeMap) -> void:
	ice_map = map if map.frozen else null
	ice_holes.clear()
	if map.frozen:
		map.solid[Vector2i(SHACK_AT.floor())] = true
	lake_now = map.state
	if lake_now != "":
		set_flag("lake_drawn")


func road_ask_ready() -> bool:
	return at_onota() and flag("saw_old_road") and not goals.has("drawdown")


func on_asked_road() -> void:
	open_goal("drawdown")
	map_hint.emit(GATE_AT, "Dam gate")


func road_tell_ready() -> bool:
	return at_onota() and goal_open("drawdown") and "road" in goals["drawdown"].steps


func on_road_told() -> void:
	tick_step("drawdown", "wayne")
	set_flag("drawdown_done")
	map_unhint.emit("Dam gate")
	map_hint.emit(LAKEHOUSE_AT, "Lakehouse")


## Lakebed things you haven't picked up yet.
func lakebed_left() -> bool:
	for id in LOOKS:
		if LOOKS[id].get("map", &"") == ONOTA and not id in taken:
			return true
	return false


## Can the gate be opened? The first time, and again if there's still something down there.
func gate_ready() -> bool:
	return flag("gate_free") and lake_now != "down" and not (gate_day >= 0 and WorldClock.day <= gate_day + DRAW_DAYS) \
			and (goal_open("drawdown") or lakebed_left())


func _onota_poll() -> String:
	if player_tile == Vector2.INF:
		return ""
	if not flag("saw_old_road"):
		for e in OLD_ROAD_ENDS:
			if player_tile.distance_to(e) < 4.0:
				set_flag("saw_old_road")
				think_once("old_road")
				map_hint.emit(e, "Old road")
				break
	if ice_map and ice_map.on_ice(player_tile * LakeMap.TILE):
		think_once("lake_froze")
	match lake_now:
		"down":
			think_once("lake_down")
			if goal_open("drawdown") and not "road" in goals["drawdown"].steps:
				for m in ROAD_MIDDLE:
					if player_tile.distance_to(m) < 2.2:
						tick_step("drawdown", "road")
						think_once("road_walked")
						break
		"thin":
			think_once("lake_back")
	return ""


func _onota_nearest(at: Vector2) -> Dictionary:
	var best := {"d": INF}   # (filled in place: a lambda can't reassign the locals it sees)
	var consider := func(kind: String, id: String, label: String, pos: Vector2, reach: float) -> void:
		var d := at.distance_to(pos)
		if d <= reach and d < float(best.d):
			best.merge({"d": d, "kind": kind, "id": id, "label": label, "pos": pos}, true)
	if goals.has("drawdown"):
		for j in GATE_JUNK:
			if not j[0] in gate_junk:
				consider.call("gate_junk", j[0], "Pull out", j[2], GATE_REACH)
		if gate_junk.size() >= GATE_JUNK.size():
			if not flag("gate_free"):
				consider.call("gate_wheel", "", "Pry wheel" if GameState.has_gear(&"pry_bar") else "Stuck wheel", GATE_AT, GATE_REACH)
			elif gate_ready():
				consider.call("gate_open", "", "Open gate", GATE_AT, GATE_REACH)
	if lake_now == "down":
		for id in LOOKS:
			var lk: Dictionary = LOOKS[id]
			if lk.get("map", &"") == ONOTA and not id in taken:
				consider.call("look", id, LOOK_LABELS[lk.kind], lk.pos, LOOK_REACH)
	if flag("drawdown_done"):
		consider.call("lakehouse", "", "Lakehouse", LAKEHOUSE_AT, LAKEHOUSE_REACH)
	if not best.has("kind"):
		return {}
	best.erase("d")
	return best


func _gate_act(t: Dictionary) -> String:
	match String(t.kind):
		"gate_junk":
			if String(t.id) in gate_junk:
				return ""
			gate_junk.append(String(t.id))
			Camp.acted.emit("pickup")
			if gate_junk.size() >= GATE_JUNK.size():
				tick_step("drawdown", "rack")
			changed.emit()
			return "Junk %d/%d" % [gate_junk.size(), GATE_JUNK.size()]
		"gate_wheel":
			if not GameState.has_gear(&"pry_bar"):
				return "Need a pry bar"
			set_flag("gate_free")
			WorldClock.advance(30.0)
			Camp.drain(8.0)
			tick_step("drawdown", "wheel")
			changed.emit()
			return "Wheel's free"
		"gate_open":
			if not gate_ready():
				return ""
			gate_day = WorldClock.day
			WorldClock.advance(10.0)
			tick_step("drawdown", "open")
			think_once("gate_open")
			changed.emit()
			return "Gate open"
	return ""


## The next pike rung Wayne can tell ("" if nothing's new): once the lake's back up, then
## once you've caught an ordinary northern pike here.
func pike_next() -> String:
	if not at_onota() or not flag("drawdown_done") or lake_now != "thin" or flag("big_pike_caught"):
		return ""
	if not rumors.has("pike1"):
		return "pike1"
	return "pike2" if flag("onota_pike") and not rumors.has("pike2") else ""


func tell_pike(r: String) -> void:
	hear_rumor(r)
	if r == "pike2":
		map_hint.emit(PIKE_AT, "?")


## It bites once you've heard both of Wayne's rungs, in the morning.
func pike_can_bite() -> bool:
	var h := WorldClock.hour()
	return legend_here() and rumors.has("pike2") and h >= PIKE_HOURS.x and h <= PIKE_HOURS.y


func on_big_pike() -> void:
	if flag("big_pike_caught"):
		return
	set_flag("big_pike_caught")
	add_find("pike")
	for r in PIKE_RUNGS:
		if rumors.has(r):
			rumors[r].state = "confirmed"
	changed.emit()


# ------------------------------------------------------------ save

func to_dict() -> Dictionary:
	var live := boat_ref != null and is_instance_valid(boat_ref) and active() and boat_ref.position.x > -1000.0
	if live and jon == "water" and boat_map == jon_map and boat_ref.kind == hull:
		jon_spot = boat_ref.position
		jon_heading = boat_ref.heading
	# (only the home canoe: away, the boat is the boatyard's, also while a bus or truck back
	# home saves on the way; in the truck bed it's off the map)
	if live and boat_map == GameState.HOME_MAP and not canoe_in_bed and boat_ref.kind == &"canoe":
		canoe_spot = boat_ref.position
		canoe_heading = boat_ref.heading
		canoe_ashore = boat_ref.ashore or boat_ref.carried
	return {"intro_seen": intro_seen, "met_keeper": met_keeper, "goals": goals.duplicate(true),
		"rumors": rumors.duplicate(true), "tips": tips.duplicate(true), "found": found.duplicate(true),
		"thoughts": thoughts_had.duplicate(), "pinned": pinned, "unread": unread,
		"flags": flags.duplicate(), "dam_junk": dam_junk_taken.duplicate(), "treatments": treatments,
		"canoe": [canoe_spot.x, canoe_spot.y, canoe_heading, canoe_ashore] if canoe_spot != Vector2.INF else [],
		"largemouth": largemouth, "catches": catches, "trophies": trophies.duplicate(),
		"taken": taken.duplicate(), "old_finds": old_finds.duplicate(),
		"barrel": barrel, "barrel_spot": [barrel_spot.x, barrel_spot.y] if barrel_spot != Vector2.INF else [],
		"truck": truck, "truck_parts": truck_parts.duplicate(), "truck_ready_day": truck_ready_day,
		"truck_at": String(truck_at), "canoe_in_bed": canoe_in_bed, "cart_part": cart_part,
		"cart": [String(cart_map), cart_spot.x, cart_spot.y, cart_yaw, cart_held, cart_in_truck] if cart_spot != Vector2.INF else [String(cart_map), cart_held, cart_in_truck],
		"trailer": trailer, "trailer_parts": trailer_parts.duplicate(), "trailer_ready_day": trailer_ready_day,
		"trailer_at": [String(trailer_map), trailer_spot.x if trailer_spot != Vector2.INF else 0.0, trailer_spot.y if trailer_spot != Vector2.INF else 0.0, trailer_heading, trailer_hitched],
		"hull": String(hull), "prop": prop,
		"jon": [jon, String(jon_map), jon_spot.x if jon_spot != Vector2.INF else 0.0, jon_spot.y if jon_spot != Vector2.INF else 0.0, jon_heading],
		"fines": fines.duplicate(), "ticket": ticket, "parked_min": parked_min,
		"part_spots": _vec_dict(part_spots), "truck_parked": _park_dict(),
		"asked_water": asked_water, "harry_swap": harry_swap,
		"ladder_taken": ladder_taken.duplicate(), "ladder_binned": ladder_binned, "plank": plank, "count_year": count_year,
		"plants_dug": plants_dug.duplicate(), "cuttings": cuttings, "beds": beds.duplicate(), "plants_rooted": plants_rooted,
		"rocks_marked": rocks_marked.duplicate(), "clams_mapped": clams_mapped.duplicate(), "survey_hint_day": survey_hint_day, "lead_day": lead_day,
		"gate_junk": gate_junk.duplicate(), "gate_day": gate_day,
		"shells": [shells_dug.duplicate(), pails, shell_beds.duplicate(), shells_settled],
		"trip": trip.duplicate(true), "trip_last": trip_last.duplicate()}


func from_dict(d: Dictionary) -> void:
	intro_seen = bool(d.get("intro_seen", true))
	met_keeper = bool(d.get("met_keeper", false))
	goals = (d.get("goals", {}) as Dictionary).duplicate(true)
	for id in goals:
		goals[id].steps = Array(goals[id].get("steps", []))
	rumors = (d.get("rumors", {}) as Dictionary).duplicate(true)
	tips = (d.get("tips", {}) as Dictionary).duplicate(true)
	found = (d.get("found", {}) as Dictionary).duplicate(true)
	thoughts_had = Array(d.get("thoughts", []))
	pinned = String(d.get("pinned", ""))
	unread = bool(d.get("unread", false))
	flags = (d.get("flags", {}) as Dictionary).duplicate()
	dam_junk_taken = Array(d.get("dam_junk", []))
	treatments = int(d.get("treatments", 0))
	asked_water = int(d.get("asked_water", 1 if goal_done("ask_water") else 0))
	harry_swap = int(d.get("harry_swap", 0))
	ladder_taken = Array(d.get("ladder_taken", []))
	ladder_binned = int(d.get("ladder_binned", 0))
	plank = String(d.get("plank", ""))
	count_year = int(d.get("count_year", -1))
	plants_dug = Array(d.get("plants_dug", []))
	cuttings = int(d.get("cuttings", 0))
	beds = (d.get("beds", {}) as Dictionary).duplicate()
	plants_rooted = bool(d.get("plants_rooted", false))
	rocks_marked = Array(d.get("rocks_marked", [])).map(func(v): return int(v))   # (JSON brings numbers back as floats)
	clams_mapped = Array(d.get("clams_mapped", [])).map(func(v): return int(v))
	survey_hint_day = int(d.get("survey_hint_day", -1))
	lead_day = int(d.get("lead_day", -1))
	gate_junk = Array(d.get("gate_junk", []))
	gate_day = int(d.get("gate_day", -1))
	var sh: Array = d.get("shells", [[], 0, {}, false])
	shells_dug = Array(sh[0]).map(func(v): return int(v))
	pails = int(sh[1])
	shell_beds = (sh[2] as Dictionary).duplicate()
	shells_settled = bool(sh[3])
	if tips.has("gwam_water") and not goals.has("plants"):
		goals["plants"] = {"state": "open", "steps": [], "day": WorldClock.day}   # (a save from before the plants)
	largemouth = int(d.get("largemouth", 0))
	catches = int(d.get("catches", 0))
	trophies = (d.get("trophies", {}) as Dictionary).duplicate()
	taken = Array(d.get("taken", []))
	old_finds = (d.get("old_finds", {}) as Dictionary).duplicate()
	var c: Array = d.get("canoe", [])
	canoe_spot = Vector2(float(c[0]), float(c[1])) if c.size() >= 4 else Vector2.INF
	canoe_heading = float(c[2]) if c.size() >= 4 else 0.0
	canoe_ashore = bool(c[3]) if c.size() >= 4 else true
	barrel = String(d.get("barrel", "buried"))
	var bs: Array = d.get("barrel_spot", [])
	barrel_spot = Vector2(float(bs[0]), float(bs[1])) if bs.size() == 2 else Vector2.INF
	truck = String(d.get("truck", "wreck"))
	truck_parts = Array(d.get("truck_parts", []))
	truck_ready_day = int(d.get("truck_ready_day", -1))
	truck_at = StringName(d.get("truck_at", ""))
	canoe_in_bed = bool(d.get("canoe_in_bed", false))
	cart_part = String(d.get("cart_part", ""))
	var ct: Array = d.get("cart", [])
	cart_map = &""
	cart_spot = Vector2.INF
	cart_yaw = 0.0
	cart_held = false
	cart_in_truck = false
	if ct.size() == 6:
		cart_map = StringName(ct[0])
		cart_spot = Vector2(float(ct[1]), float(ct[2]))
		cart_yaw = float(ct[3])
		cart_held = bool(ct[4])
		cart_in_truck = bool(ct[5])
	elif ct.size() == 3:
		cart_map = StringName(ct[0])
		cart_held = bool(ct[1])
		cart_in_truck = bool(ct[2])
	elif barrel == "carried" or cart_part != "":
		cart_held = true   # (a save from before the cart was a thing: you were pushing it)
		cart_map = &"turner_pond"
	trailer = String(d.get("trailer", ""))
	trailer_parts = Array(d.get("trailer_parts", []))
	trailer_ready_day = int(d.get("trailer_ready_day", -1))
	var ta: Array = d.get("trailer_at", ["", 0.0, 0.0, 0.0, false])
	trailer_map = StringName(ta[0])
	trailer_spot = Vector2(float(ta[1]), float(ta[2]))
	trailer_heading = float(ta[3])
	trailer_hitched = bool(ta[4])
	var jb: Array = d.get("jon", ["", "", 0.0, 0.0, 0.0])
	jon = String(jb[0])
	hull = StringName(d.get("hull", "jon"))
	prop = String(d.get("prop", ""))
	jon_map = StringName(jb[1])
	jon_spot = Vector2(float(jb[2]), float(jb[3]))
	jon_heading = float(jb[4])
	fines = (d.get("fines", {}) as Dictionary).duplicate()
	ticket = bool(d.get("ticket", false))
	parked_min = float(d.get("parked_min", -1.0))
	part_spots = {}
	truck_parked = {}
	trip = d.get("trip", {})
	trip_last = Array(d.get("trip_last", []))
	var tp: Dictionary = d.get("truck_parked", {})
	for k in tp:
		truck_parked[String(k)] = [Vector2(float(tp[k][0]), float(tp[k][1])), float(tp[k][2])]
	var ps: Dictionary = d.get("part_spots", {})
	for k in ps:
		part_spots[String(k)] = Vector2(float(ps[k][0]), float(ps[k][1]))
	changed.emit()


func _park_dict() -> Dictionary:
	var out := {}
	for k in truck_parked:
		out[k] = [truck_parked[k][0].x, truck_parked[k][0].y, truck_parked[k][1]]
	return out


static func _vec_dict(dv: Dictionary) -> Dictionary:
	var out := {}
	for k in dv:
		out[k] = [dv[k].x, dv[k].y]
	return out
