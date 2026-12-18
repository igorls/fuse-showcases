var O = require("FuseJS/Observable");
var Storage = require("FuseJS/Storage");
var catalog = require("Catalog");
var plan = require("Plan");
var art = require("Artwork");
var graph = require("Walkways");
var calendar = require("Calendar");
var fs = require("FuseJS/FileSystem");
var storeKey = "fuse-27-weekender-v1.json";
var restored = {};
var storageFailure = O(false);
try {
    restored = JSON.parse(Storage.readSync(storeKey) || "{}") || {};
} catch (e) { storageFailure.value = true; }

var itinerary = plan.restore(restored.plan);
var guest = O(typeof restored.guest === "string" ? restored.guest.slice(0,24) : "Festival guest");
var passCode = require("PassCode");
var palette=["#DEFF47","#FF8C62","#C4A4FF","#78E8FA","#FF95CE"];
var ink = O(palette.indexOf(restored.ink)>=0 ? restored.ink : palette[0]);
var flip=O(false), editing=O(false), draft=O(guest.value), swatch=O(ink.value);
var errorName=O(false), passNumber=guest.map(passCode.serial);
draft.onValueChanged(module,function(v){if((v||"").trim()) errorName.value=false;});
var swatches=list(palette.map(function(color){
    return {tone:color, chosen:swatch.map(function(v){return v===color;}),
        use:function(){swatch.value=color;}};
}));
function editPass() {
    draft.value=guest.value;
    swatch.value=ink.value;
    flip.value=false;editing.value=true;errorName.value=false;
}
function cancelPass() { editing.value=false; errorName.value=false; }
function savePass() {
    var name=(draft.value||"").replace(/\s+/g," ").trim();
    if (!name || name.length>24) { errorName.value=true;return; }
    guest.value=name;ink.value=swatch.value;
    persist();
    cancelPass();
}
function openPass(){flip.value=false;cancelPass();push("pass");}

var reduced = O(restored.reduced === true);
var gain = O(typeof restored.gain === "number" ? Math.min(1,Math.max(0,restored.gain)) : 0.35);

function persist() {
    try {
        var ok = Storage.writeSync(storeKey, JSON.stringify({
            version:1, plan:itinerary.map(function(a) {return a.id;}),
            guest:guest.value, ink:ink.value, reduced:reduced.value, gain:gain.value
        }));
        storageFailure.value = ok === false;
    } catch (e) { storageFailure.value = true; }
}

var volumeTimer;
gain.onValueChanged(module,function(){
    if (volumeTimer) clearTimeout(volumeTimer);
    volumeTimer=setTimeout(function(){volumeTimer=null;persist();},360);
});
function list(array) { var source = O(); source.replaceAll(array); return source; }
var currentTab = O("discover");
var screen = O("discover");
var tabs = list(art.nav.map(function(row) {
    return {title:row[1], icon:row[2], active:currentTab.map(function(v){return v===row[0];}),
        visit:function(){go(row[0]);}};
}));
function go(path) {
    currentTab.value=path;
    screen.value=path;
    if (reduced.value) router.modify({how:"Goto",path:[path,{}],transition:"Bypass"});
    else router.goto(path);
}
function syncPage() {
    router.getRoute(function(parts) {
        var path = parts[0] || "discover";
        screen.value = path;
        if (art.nav.some(function(row){ return row[0] === path; })) currentTab.value = path;
    });
}
function push(path) {
    if (screen.value===path) return;
    screen.value=path;
    if (reduced.value) router.modify({how:"Push",path:[path,{}],transition:"Bypass"});
    else router.push(path);
}
function back() {
    if (conflictOpen.value) { dismissClash(); return; }
    router.goBack();
}
var selected = O();
var acts = catalog.acts.map(function(item) {
    var a = {};
    Object.keys(item).forEach(function(k) { a[k]=item[k]; });
    a.word = art.word[a.id] || "";
    a.hasWord = !!a.word;
    a.caps = a.name.toUpperCase();
    a.edition = "Nº "+("0"+(a.index+1)).slice(-2)+" / 15";
    a.printDate = a.dayLabel.toUpperCase()+" MAR 2027   /   "+a.time;
    a.makePoster = function(){openPoster(a);};
    a.wordWidth = [178,201,155][a.index] || 160;
    a.largeWord = Math.round(a.wordWidth*1.46);
    a.heroSlot = a.dayLabel + " Mar   /   " + a.time + "   /   " + a.stage;
    a.slot = a.dayLabel + "   ·   " + a.time + "   ·   " + a.stage;
    a.timeRange = a.time+" – "+a.finish+(a.end>=1440?"  +1 day":"");
    a.tempo = a.bpm + " BPM";
    a.byline = a.name + "   /   " + a.genre;
    a.origin = a.city+"   ·   "+a.genre;
    a.saved = O(false);
    a.sounding = O(false);
    a.open = function() { selected.value=a; push("artist"); };
    a.save = function() { stageChange(item); };
    a.listen = function() { switchTrack(a); };
    a.locate = function() { showPlace(3,a.venue); };
    a.planLabel = a.saved.map(function(v){return v ? "Remove from my plan" : "Add to my plan";});
    a.playLabel = a.sounding.map(function(v){return v ? "Pause" : "Play";});
    return a;
});
selected.value=acts[0];
function forView(item) { return acts[item.index]; }
var deckIndex=O(0);
var posterAct=O(acts[0]);
function openPoster(a) { posterAct.value=a;push("poster"); }
function changePoster(by) { posterAct.value=acts[(posterAct.value.index+by+acts.length)%acts.length]; }
var day=O(0), venue=O(-1), query=O(""), matches=O(), empty=O(false);
function findSets() {
    var q=(query.value||"").trim();
    var result=plan.search(q,q?-1:day.value,venue.value);
    matches.replaceAll(result.map(forView));
    empty.value=!result.length;
}
function filterOptions(title,field,choices) {
    return list(choices.map(function(v,i) {
        return { name:v, on:field.map(function(x){return x===i+title;}),
            choose:function(){field.value=i+title; if(field===day) query.value="";} };
    }));
}
var dates=filterOptions(0,day,catalog.days.map(function(d){return d.short;}));
var venues=filterOptions(-1,venue,["All stages","Silo","Pátio","Túnel"]);
function resetSearch() { query.value=""; venue.value=-1; }
function showLineup() { resetSearch(); day.value=deckIndex.value; go("lineup"); }
[day,venue,query].forEach(function(f) { f.onValueChanged(module,findSets); });
findSets();

var groups=O(), exportMessage=O(""), saved=O(), count=O(0), total=O(""), conflictOpen=O(false), conflictText=O(""), replaceLabel=O("");
var modalTitle=O(""), clearing=false;
var pending, undoPlan, message=O(""), toast=O(false), noticeTimer;
function refreshPlan() {
    acts.forEach(function(a){a.saved.value=itinerary.some(function(x){return x.id===a.id;});});
    saved.replaceAll(itinerary.map(forView));
    exportMessage.value="";
    groups.replaceAll(catalog.days.map(function(d,i) {
        var origin=3, lastEnd=null;
        var rows=itinerary.filter(function(a){return a.day===i;}).map(function(a) {
            var from=origin, leg=graph.walk(from,a.venue), gap=lastEnd===null?Infinity:a.start-lastEnd;
            origin=a.venue;
            lastEnd=a.end;
            var text=leg.minutes ? leg.minutes+" min from "+leg.from : "Same stage";
            return {item:forView(a), walkLabel:text, rush:gap<leg.minutes,
                leaveTime:"Leave "+leg.from+" by "+catalog.clock(a.start-leg.minutes)+" to catch the start.",
                route:function(){showPlace(from,a.venue);} };
        });
        return {title:d.title, date:d.date, rows:list(rows), number:rows.length};
    }).filter(function(g){return g.number>0;}));
    count.value=itinerary.length;
    var mins=plan.minutes(itinerary);
    total.value=count.value+(count.value===1?" set":" sets")+"   ·   "+Math.floor(mins/60)+"h "+(mins%60)+"m";
}
function flash(line) {
    message.value=line;
    toast.value=true;
    if (noticeTimer) clearTimeout(noticeTimer);
    noticeTimer=setTimeout(function(){noticeTimer=null;toast.value=false;},2700);
}
function commitPlan(next,line) {
    undoPlan=itinerary;
    itinerary=next;
    refreshPlan();
    persist();
    flash(line);
}
function stageChange(next) {
    if (forView(next).saved.value) {
        commitPlan(itinerary.filter(function(x){return x.id!==next.id;}),next.name+" removed");
        return;
    }
    var overlap=plan.conflicts(itinerary,next);
    if (overlap.length) {
        toast.value=false;
        pauseTime();
        clearing=false;
        pending=next;
        modalTitle.value="Two sets at the same time";
        conflictText.value=next.name+" ("+next.time+" – "+next.finish+") overlaps with "+
            overlap.map(function(x){return x.name+" ("+x.time+" – "+x.finish+")";}).join(" and ")+".";
        replaceLabel.value="Switch to "+next.name;
        conflictOpen.value=true;
    } else commitPlan(plan.add(itinerary,next),next.name+" added to My plan");
}
function loadSample() {
    if (!itinerary.length) commitPlan(plan.restore(catalog.samplePlan),"Sample plan added");
}
function clearPlan() {
    if (!itinerary.length) return;
    toast.value=false;
    clearing=true;
    pending=null;
    modalTitle.value="Clear your plan?";
    conflictText.value="Remove all saved sets for the weekend. Your pass and exported files will stay as they are.";
    replaceLabel.value="Clear all sets";
    conflictOpen.value=true;
}
function dismissClash() { pending=null;clearing=false;conflictOpen.value=false; }
function confirmChange() {
    var a=pending, reset=clearing;
    dismissClash();
    if (reset) commitPlan([],"Plan cleared");
    else if (a) commitPlan(plan.add(itinerary,a),"Switched to "+a.name);
}
function undo() {
    if (undoPlan) { itinerary=undoPlan; undoPlan=null; refreshPlan(); persist(); }
    toast.value=false;
}
refreshPlan();

var track=O(acts[0]), playing=O(false), loaded=O(false), mediaError=O(false);
var warp=O(.55);
function syncPlayer() {
    acts.forEach(function(a){a.sounding.value=playing.value && a.id===track.value.id;});
}
function switchTrack(a) {
    mediaError.value=false;
    loaded.value=true;
    if (track.value.id!==a.id) {
        track.value=a;
        playing.value=true;
    } else playing.value=!playing.value;
    syncPlayer();
}
function stepTrack(step) { switchTrack(acts[(track.value.index+step+acts.length)%acts.length]); }
function toggle() { switchTrack(track.value); }
function stop() { playing.value=false; loaded.value=false; syncPlayer(); }
function onMediaError() { playing.value=false; mediaError.value=true; syncPlayer(); }
function showStudio() { go("studio"); }
var scope=O(false), spinning=O(false);
function spinDisc() { spinning.value=playing.value && !reduced.value && screen.value==="studio" && !scope.value; }
[playing,screen,reduced,scope].forEach(function(f){f.onValueChanged(module,spinDisc);});
function percent(v){return Math.round(v * 100)+"%";}
var mini=O(false);
function updateMini(){mini.value=loaded.value && screen.value!=="studio" && screen.value!=="lights";}
screen.onValueChanged(module,updateMini);
loaded.onValueChanged(module,updateMini);
function exportPlan() {
    if (!itinerary.length) return;
    try {
        var now=Date.now(), path=fs.dataDirectory+"/Fuse27-"+now+".ics";
        var payload=calendar.render(itinerary,now);
        fs.writeTextToFileSync(path,payload);
        if (fs.readTextFromFileSync(path).trim()!==payload.trim()) throw new Error("Incomplete file");
        exportMessage.value="Calendar saved to "+path;
    } catch(e) {
        exportMessage.value="Couldn’t save the calendar. Check local storage and try again.";
    }
}

var origin=O(3), destination=O(0), route=O(""), distance=O(""), targetInfo=O(), nearby=O();
var mapPins=list(catalog.places.map(function(p,i){
    return {name:p.name, hue:p.color, left:(p.x*100)+"%", top:(p.y*100)+"%",
        here:destination.map(function(n){return n===i;}), start:origin.map(function(n){return n===i;}),
        pick:function() { setLocation(i); }};
}));
function renderMap() {
    var i=destination.value, p=catalog.places[i], leg=graph.walk(origin.value,i);
    route.value=leg.path;
    distance.value=leg.minutes ? leg.minutes+" min walk   ·   "+leg.metres+" m from "+leg.from : "Your starting point";
    targetInfo.value=p;
    nearby.replaceAll(acts.filter(function(a){return a.venue===i;}).sort(plan.compare));
}
function setLocation(i) {
    if (origin.value===i) origin.value=destination.value;
    destination.value=i; renderMap();
}
function showPlace(from,to) {
    resetMap();
    origin.value=from;
    destination.value=to;
    renderMap();
    go("map");
}
function startHere() {
    var next=destination.value;
    destination.value=origin.value;
    origin.value=next;
    renderMap();
}
renderMap();
var zoom=O(1), pan=O([0,0]);
function resetMap(){zoom.value=1;pan.value=[0,0];}
function changeZoom(by){zoom.value=Math.max(1,Math.min(2.6,zoom.value+by));if(zoom.value===1)resetMap();}


// A deliberately simulated clock. Real music and this schedule run independently.
var axis=require("Showtime");
var dateIndex=O(0), cursor=O(axis.fraction(22*60+10)), ticking=O(false);
var timeDays=filterOptions(0,dateIndex,catalog.days.map(function(d){return d.short;}));
var timeText=O(""), tomorrow=O(false), ticker, lastMinute=-1, dayLanes=[];
var stageLanes=list(catalog.places.slice(0,3).map(function(place,index){
    var row={place:place.name, hue:place.color, bars:O(), status:O(""), focusAct:O(), live:O(false), show:O(false),
        locateStage:function(){showPlace(3,index);} };
    dayLanes.push(row);
    return row;
}));
function pauseTime(){
    if (ticker) { clearInterval(ticker);ticker=null; }
    ticking.value=false;
}
function setTime(){
    var t=axis.minute(cursor.value);
    if (t===lastMinute) return;
    lastMinute=t;
    timeText.value=catalog.clock(t);
    tomorrow.value=t>=1440;
    dayLanes.forEach(function(lane){
        var now=axis.stageAt(lane.sets,t);
        lane.status.value=now.status;
        lane.live.value=now.live;
        lane.show.value=!!now.act;
        if (now.act && lane.focusAct.value!==forView(now.act)) lane.focusAct.value=forView(now.act);
    });
}
function changeDay(){
    pauseTime();
    dayLanes.forEach(function(lane,i){
        lane.sets=axis.shows(dateIndex.value,i);
        lane.bars.replaceAll(lane.sets.map(function(item) {
            return { x:(100*axis.fraction(item.start))+"%", span:(100*(item.end-item.start)/axis.duration)+"%",
                     color:item.color, bookmarked:forView(item).saved };
        }));
    });
    lastMinute=-1;
    setTime();
}
function rollTime(){
    if (ticking.value) return pauseTime();
    if (cursor.value>=1) cursor.value=0;
    ticking.value=true;
    ticker=setInterval(function(){
        cursor.value=Math.min(1,cursor.value+3/axis.duration);
        if (cursor.value>=1) pauseTime();
    },200);
}
changeDay();
dateIndex.onValueChanged(module,changeDay);
cursor.onValueChanged(module,setTime);
screen.onValueChanged(module,function(path){if(path!=="timeline") pauseTime();});
function openTimeline(){
    dateIndex.value=day.value;
    push("timeline");
}

var form=O(0), density=O(1), speed=O(.42), tension=O(.54), fieldRunning=O(false);
var levels=filterOptions(0,density,["2k","24k","100k","250k"]);
var forms=filterOptions(0,form,["Knot","Bloom","Spiral"]);
var pointCount=density.map(function(i){return [2000,24000,100000,250000][i];});
var immersive=O(false);
screen.onValueChanged(module,function(path) {
    if (path!=="lights") { immersive.value=false; fieldRunning.value=false; }
});
function openLights(){fieldRunning.value=!reduced.value;push("lights");}
reduced.onValueChanged(module,function(v){ if (v) fieldRunning.value=false; persist(); });
function shortcut(e) {
    var key=e.command, path=screen.value;
    if(conflictOpen.value) { if(key==="escape") dismissClash(); return; }
    if(key==="escape") {
        if(immersive.value) immersive.value=false;
        else if(path==="pass" && editing.value) cancelPass();
        else if(path==="lineup" && query.value) resetSearch();
        else if(path!==currentTab.value) back();
        else if(path!=="discover") go("discover");
        return;
    }
    if (key==="console") { if(path==="console") back(); else push("console"); return; }
    if (key==="pass") { if(path!=="pass") openPass(); return; }
    if (key==="space") {
        if (path==="studio") toggle();
        else if (path==="discover") switchTrack(acts[deckIndex.value]);
        else if (path==="artist") switchTrack(selected.value);
        else if (path==="timeline") rollTime();
        else if (path==="lights") fieldRunning.value=!fieldRunning.value;
        else if (path==="pass" && !editing.value) flip.value=!flip.value;
        return;
    }
    if (key==="previous" || key==="next") {
        var dir=key==="next"?1:-1;
        if (path==="studio") stepTrack(dir);
        if (path==="discover") deckIndex.value=(deckIndex.value+3+dir)%3;
        if (path==="poster") changePoster(dir);
        if (path==="lineup" && !query.value) day.value=(day.value+3+dir)%3;
        if (path==="timeline") { pauseTime();cursor.value=Math.max(0,Math.min(1,cursor.value+dir*15/axis.duration)); }
        if (path==="lights") form.value=(form.value+3+dir)%3;
        return;
    }
    if(art.nav.some(function(row){return row[0]===key;})) go(key);
}
module.exports = {
    shortcut:shortcut,
    timeDays:timeDays, cursor:cursor,ticking:ticking, timeText:timeText, tomorrow:tomorrow,
    stageLanes:stageLanes,openTimeline:openTimeline,rollTime:rollTime,pauseTime:pauseTime,
    posterAct:posterAct, printCover:function(){openPoster(acts[deckIndex.value]);},
    previousPoster:function(){changePoster(-1);}, nextPoster:function(){changePoster(1);},
    immersive:immersive,expandField:function(){immersive.value=!immersive.value;},
    openLights:openLights, levels:levels,forms:forms,form:form,pointCount:pointCount, speed:speed,tension:tension,
    fieldCountLabel:pointCount.map(function(n){return (n/1000)+",000 particles   /   Drag to rotate";}),
    fieldRunning:fieldRunning,freezeField:function(){fieldRunning.value=!fieldRunning.value;},
    showPlan:function(){go("plan");},
    previousCover:function(){deckIndex.value=(deckIndex.value+2)%3;},
    nextCover:function(){deckIndex.value=(deckIndex.value+1)%3;},
    syncPage:syncPage, tabs:tabs, screen:screen, back:back, showLineup:showLineup, showStudio:showStudio,
    pass:openPass, lab:function(){push("console");},
    repos:function(){push("repos");}, type:function(){push("type");}, controls:function(){push("lab");},
    flip:flip, turn:function(){flip.value=!flip.value;}, passNumber:passNumber,
    faceTime:reduced.map(function(v){return v ? 0 : .48;}),halfTime:reduced.map(function(v){return v ? 0 : .24;}),
    barcode:passNumber.map(passCode.code), swatches:swatches, swatch:swatch,
    editPass:editPass, savePass:savePass, cancelPass:cancelPass, editing:editing, draft:draft, errorName:errorName,
    guest:guest, ink:ink, reduced:reduced, storageFailure:storageFailure, persist:persist,
    deckIndex:deckIndex, deck:list(acts.slice(0,3)), picks:list([acts[3],acts[1],acts[5],acts[2],acts[9],acts[10]]),
    allActs:list(acts), selected:selected, dates:dates, venues:venues, query:query, matches:matches,
    noMatches:empty, resetSearch:resetSearch, searching:query.map(function(q){return !!(q||"").trim();}),
    mapPins:mapPins, lanes:graph.lanes, route:route, distance:distance, targetInfo:targetInfo, nearby:nearby,
    startHere:startHere, zoom:zoom, pan:pan, resetMap:resetMap, zoomIn:function(){changeZoom(.4);}, zoomOut:function(){changeZoom(-.4);},
    showGate:function(){showPlace(3,0);}, groups:groups, exportPlan:exportPlan, exportMessage:exportMessage,
    exported:exportMessage.map(function(s){return !!s;}),
    savedSets:saved, count:count, total:total, hasPlan:count.map(function(n){return n>0;}),
    loadSample:loadSample,clearPlan:clearPlan,modalTitle:modalTitle,
    conflictOpen:conflictOpen, conflictText:conflictText, replaceLabel:replaceLabel, confirmChange:confirmChange, dismissClash:dismissClash,
    undo:undo, message:message, toast:toast, playing:playing, loaded:loaded, sample:acts[0].audio, track:track,
    cueStart:track.map(function(a){return a.cueStart;}),cueLength:track.map(function(a){return a.cueLength;}),
    toggle:toggle, mini:mini, stop:stop, next:function(){stepTrack(1);},previous:function(){stepTrack(-1);},
    spinning:spinning,tempo:track.map(function(a){return a.bpm;}),grooveColor:track.map(function(a){return a.color;}),
    scope:scope, toggleScope:function(){scope.value=!scope.value;},
    scopeAction:scope.map(function(v){return v?"Vinyl":"Scope";}),gainText:gain.map(percent),warpText:warp.map(percent),
    gain:gain,warp:warp,mediaError:mediaError,onMediaError:onMediaError,
    animated:reduced.map(function(v){return !v;})
};
