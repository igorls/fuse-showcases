// FUSE / 27 is a fictional festival. All times are stage-local minutes from noon's calendar day.
// Keeping end times past 24:00 unwrapped makes midnight overlaps unambiguous.
var days = [
    { short: "Fri 12", title: "Friday", date: "12 Mar", iso: "20270312" },
    { short: "Sat 13", title: "Saturday", date: "13 Mar", iso: "20270313" },
    { short: "Sun 14", title: "Sunday", date: "14 Mar", iso: "20270314" }
];
var places = [
    { id: "silo", name: "Silo", color: "#FF663B", type: "Main stage", x: 0.27, y: 0.24,
      text: "The big room. Enter through the west doors for a step-free path to the raised viewing deck." },
    { id: "patio", name: "Pátio", color: "#CEFA53", type: "Open air", x: 0.70, y: 0.41,
      text: "An open-air dance floor under the gantry. The shaded benches run along its eastern edge." },
    { id: "tunnel", name: "Túnel", color: "#B4A0FF", type: "Club stage", x: 0.32, y: 0.64,
      text: "A low concrete arch, a quadraphonic rig and the smallest dance floor on site. Entry is from the courtyard." },
    { id: "gate", name: "Gate", color: "#F8F5EE", type: "Entry & lockers", x: 0.57, y: 0.88,
      text: "Main entrance on the south side. Meet by the clocks or leave a bag in the lockers inside the turnstiles." },
    { id: "water", name: "Water", color: "#71DDFE", type: "Refill station", x: 0.72, y: 0.68,
      text: "Refill a bottle, find a seat or pick up earplugs from the information desk by the blue lights." },
    { id: "food", name: "Food", color: "#FFC686", type: "Market", x: 0.67, y: 0.14,
      text: "Coffee, pão de queijo and late-night snacks beside the north wall. Picnic tables face the courtyard." }
];
// id, name, day, venue, start (HHMM), duration, sound, home, music, bpm, portrait, programme note
var lineup = [
    ["luma","Luma",0,0,2200,90,"Melodic techno","São Paulo","Red Shift",128,-1,
     "Luma builds her set from chopped voices and the rolling percussion of São Paulo’s night buses. Listen for the bass to drop out just before the last refrain."],
    ["davi","Davi K",1,0,2230,90,"Broken beat","Salvador","Blue Index",134,-1,
     "A drummer before he found the decks, Davi pulls a stuttering groove out of field recordings. His Silo show puts the low end right at the centre of the room."],
    ["yuki","Yuki",2,0,2130,90,"Electro pop","Tokyo","Limewire",122,-1,
     "Arpeggios scatter across a bed of fast, glassy chords. Yuki works the sampler like a second voice, cutting each phrase into smaller pieces as the set unfolds."],
    ["sol","Sol Ayo",0,1,1700,75,"House","Recife","Daybreak",119,0,
     "Sun-warmed keys and a lazy swing open the weekend. Sol slips percussion from Recife between grooves collected on the road."],
    ["nico","Nico Luz",0,2,1800,75,"Dub","Curitiba","Mormaço",96,1,
     "Nico routes a small tower of tape delays through the sound system. A single chord hangs in the air long after the beat has moved on."],
    ["iris","Íris",0,0,1930,90,"Downtempo","Lisbon","Orvalho",105,2,
     "A dusk set of hazy melodies, cut-up guitar and soft sub bass. Íris brings a box of homemade instruments to the Silo."],
    ["bento","Bento Dub",0,2,2130,90,"Deep house","Belém","Salt Lines",123,3,
     "Bento’s record bag travels from Caribbean dub to late-night house. The Túnel makes a perfect echo chamber for his long blends."],
    ["vulto","Vulto",1,2,1630,105,"Ambient","Porto Alegre","Low Orbit",90,4,
     "Small sounds become huge in Vulto’s hands. A slow bloom of strings, dusty kicks and tape hiss fills the tunnel."],
    ["noa","Noa V",1,1,1815,75,"UK garage","London","Antenna",132,5,
     "Springy two-step rhythms and a bass line you can hum. Noa learned to mix at a community radio station in East London."],
    ["mono","Mono 8",1,0,1900,90,"Acid","Belo Horizonte","Raw Material",138,6,
     "A live hardware set with no safety net. Mono 8 dials in squealing resonances and leaves space for the room to push back."],
    ["lia","Lia Mar",1,2,2330,90,"Dream house","Rio de Janeiro","Slow Flash",118,7,
     "Lia closes the tunnel with warm tape chords and a gently shifting pulse. The final half hour rolls past midnight."],
    ["kai","Kai Ito",2,1,1600,90,"Jazz house","Osaka","Crosswind",116,8,
     "Kai samples jazz trios and outdoor markets, editing them into compact, playful hooks. Catch the first set of Sunday in the open air."],
    ["ion","Ion Club",2,2,1745,75,"Electro","Brasília","Metal Sky",130,9,
     "A mirrored helmet and a rack of machines. Ion Club threads bright, brittle synth lines through a stack of old drum breaks."],
    ["maya","Maya Rosa",2,0,1830,90,"Baile bass","Rio de Janeiro","Pedra Rosa",140,10,
     "Maya’s percussion cuts through the crowd in short bursts. A set made for the stretch between the last daylight and the first spotlights."],
    ["leo","Leo Vale",2,1,2030,90,"Minimal","Buenos Aires","Side Street",126,11,
     "A stripped-down session from the south side of Buenos Aires. Tiny rhythmic changes carry a single looping motif into the dark."]
];
function clock(minutes) {
    return ("0" + (Math.floor(minutes / 60) % 24)).slice(-2) + ":" + ("0" + minutes % 60).slice(-2);
}
// Half-second keyframe alignment, plus a silent margin so a late UI
// frame at the end of a loop cannot start the next artist by accident.
var offset=0;
var acts = lineup.map(function(r, index) {
    var start = Math.floor(r[4] / 100) * 60 + r[4] % 100;
    var p = r[10], day = days[r[2]], place = places[r[3]];
    var cueStart=offset, cueLength=Math.round(44100*1920/r[9])/44100;
    var cueSpan=Math.ceil((cueLength+.4)*2)/2;
    offset+=cueSpan;
    return {
        id: r[0], name: r[1], index: index, day: r[2], venue: r[3], start: start, end: start + r[5],
        dayLabel: day.short, fullDate: day.title + ", " + day.date, stage: place.name, color: place.color,
        time: clock(start), finish: clock(start + r[5]), length: r[5] + " min", genre: r[6], city: r[7],
        song: r[8], bpm: r[9], bio: r[11], cover: "Art/" + (p < 0 ? r[0] : "artists") + ".png",
        audio: "Music/Fuse27.mp4", cueStart:cueStart, cueLength:cueLength, cueSpan:cueSpan, tile: p,
        photoW: p < 0 ? "100%" : "404%", photoH: p < 0 ? "100%" : "303%",
        photoX: p < 0 ? "0%" : (-101 * (p % 4) - 0.5) + "%",
        photoY: p < 0 ? "0%" : (-101 * Math.floor(p / 4) - 0.5) + "%"
    };
});
module.exports = { samplePlan:["sol","iris","luma","vulto","noa","davi","ion","yuki"], days:days, places:places, acts:acts, clock:clock };

