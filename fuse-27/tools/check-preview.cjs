// A stdio client for the real fuse-preview tools. This drives a running app.
// node tools/check-preview.cjs [--exercise] [--media] [--network]
const {spawn}=require("node:child_process");
const fs=require("node:fs");
const path=require("node:path");
const readline=require("node:readline");
const assert=require("node:assert/strict");
const catalog=require("../Catalog");
const root=path.resolve(__dirname,"..");
const cli=process.env.FUSE_PREVIEW_DLL || path.resolve(root,"../../fuse-preview/src/FusePreview.Cli/bin/Debug/net10.0/fuse-preview.dll");
assert.ok(fs.existsSync(cli),"Point FUSE_PREVIEW_DLL at the built preview CLI.");
const output=path.join(root,"build","checks",String(Date.now()));
fs.mkdirSync(output,{recursive:true});
const dataDir=path.join(root,"build","preview","desktop","fs_data");
const child=spawn("dotnet",[cli,"mcp",root],{windowsHide:true,stdio:["pipe","pipe","inherit"]});
const pending=new Map();
let seq=0;
function send(obj) { child.stdin.write(JSON.stringify({jsonrpc:"2.0",...obj})+"\n"); }
readline.createInterface({input:child.stdout}).on("line",line=>{
    let r;
    try {r=JSON.parse(line);} catch {return;}
    const p=pending.get(r.id);
    if (!p) return;
    pending.delete(r.id);clearTimeout(p.timer);
    if (r.error) p.reject(Error(r.error.message)); else p.resolve(r.result);
});
child.once("exit",code=>{
    for(const p of pending.values()){clearTimeout(p.timer);p.reject(Error("MCP exited "+code));}
    pending.clear();
});
function rpc(method,params) {
    return new Promise((resolve,reject)=>{
        const id=++seq;
        const timer=setTimeout(()=>{pending.delete(id);reject(Error("Timeout in "+method));},30000);
        pending.set(id,{resolve,reject,timer});
        send({id,method,params});
    });
}
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const report={started:new Date().toISOString(),checks:[],samples:{},playback:[]};
let barH=0;
function pass(description) {report.checks.push(description);console.log("PASS",description);}
async function tool(name,args={}) {
    const result=await rpc("tools/call",{name,arguments:args});
    const s=result.content.filter(c=>c.type==="text").map(c=>c.text).join("\n");
    if(result.isError) throw Error(name+" failed: "+s);
    return name==="screenshot" ? Buffer.from(result.content.find(c=>c.type==="image").data,"base64") : s;
}
const tree=()=>tool("get_element_tree");
async function snap(label) {fs.writeFileSync(path.join(output,label+".png"),await tool("screenshot"));}
async function tap(x,y){
    const args=typeof x==="number"?{x,y}:x[0]==="#"?{target:x}:{label:x};
    const msg=await tool("tap",args);
    assert.match(msg,/^Tapped /,String(x)+" — "+msg);
}
async function swipe(x,y,direction,distance,seconds=.36){
    assert.match(await tool("swipe",{x,y,direction,distance,seconds}),/^Swiped /);
}
async function scroll(target,direction,amount) {
    assert.match(await tool("scroll",{target,direction,amount}),/^Scrolled /);
}
async function type(target,text) {
    assert.match(await tool("type_text",{target,text}),/^Set /);
}
async function value(target) {
    const e=JSON.parse(await tool("inspect_element",{target}));
    return e.properties.find(([name])=>name==="Value")?.[1];
}
async function data(){
    const read=await tool("run_javascript",{code:"require('FuseJS/Storage').readSync('fuse-27-weekender-v1.json')"});
    return JSON.parse(JSON.parse(read) || "{}");
}
async function sample(name){report.samples[name]=JSON.parse(await tool("get_stats"));}
async function waitUntil(f,ms=5000) {
    const limit=Date.now()+ms;
    do {if(await f()) return; await sleep(130);} while(Date.now()<limit);
    throw Error("Timed out waiting for "+String(f));
}
async function verify(){
    assert.match(await tool("get_problems"),/^No problems/);
    const log=await tool("get_log");
    assert.doesNotMatch(log,/App: Error|[Ee]rror:|not found in data context|Unhandled exception/);
}
async function debug(aid,on){await tool("set_debug_aid",{aid,on});}
async function exported(ext,save){
    const before=new Set(fs.existsSync(dataDir)?fs.readdirSync(dataDir):[]);
    await save();
    let file;
    await waitUntil(()=>{file=fs.readdirSync(dataDir).find(f=>f.endsWith(ext)&&!before.has(f));return !!file;});
    return fs.readFileSync(path.join(dataDir,file));
}

async function profile() {
    await tap(145,155+barH); await tap("#artistBack");
    await sample("discoverBefore");
    const log=[];
    await debug("bounds",true);
    try {await snap("bounds");} finally {await debug("bounds",false);}
    await debug("triggers",true);
    try {await tap(145,155+barH);await tap("#artistBack");log.push(await tool("get_log"));}
    finally {await debug("triggers",false);}
    assert.doesNotMatch(log[0],/App: Error|Unhandled exception/);
    fs.writeFileSync(path.join(output,"triggers.txt"),log.join("\n"));
    for(let i=0;i<7;i++) {await tap(145,155+barH);await tap("#artistBack");}
    await sample("discoverAfter");
    assert.ok(report.samples.discoverAfter.elements <= report.samples.discoverBefore.elements+5,"Active element count grew on eight round trips.");
    pass("Eight artist round trips, trigger log and bounding boxes");
}
async function exercise() {
    const first=await data();
    assert.equal(first.plan.length,0,"Run the planner exercise only on an empty test itinerary");
    await tap("Lineup"); await tap("Fri 12"); await tap("All stages");
    await tap(339,504+barH);
    assert.deepEqual((await data()).plan,["bento"]);
    const lumaY=barH>0 ? (await scroll("#programme","down",76), 504+barH) : 580;
    await tap(339,lumaY);
    assert.match(await tree(),/Switch to Luma/);
    await snap("conflict");
    await tap("Keep my plan");
    assert.deepEqual((await data()).plan,["bento"]);
    await tap(339,lumaY); await tap("Switch to Luma");
    assert.deepEqual((await data()).plan,["luma"]);
    await tap("Undo");
    assert.deepEqual((await data()).plan,["bento"]);
    await tap("My plan"); await swipe(273,245+barH,"left",165);
    assert.deepEqual((await data()).plan,[]);
    await tap("Undo");
    assert.deepEqual((await data()).plan,["bento"]);
    await swipe(273,245+barH,"left",165);
    assert.deepEqual((await data()).plan,[]);
    pass("Clash cancellation, replacement, undo and swipe removal");
    await tap("#tryWeekend"); await sleep(2800);
    assert.deepEqual((await data()).plan,catalog.samplePlan);
    await snap("plan");
    await scroll("#itinerary","down",554); await snap("transfer");
    await scroll("#itinerary","down",2000);
    const events=(await exported(".ics",()=>tap("Export calendar (.ics)"))).toString("utf8");
    assert.equal(events.match(/BEGIN:VEVENT/g).length,8);
    assert.ok(events.includes("DTEND:20270314T030000Z"));
    await scroll("#itinerary","down",200); await tap("Clear plan"); await tap("Keep my plan");
    assert.deepEqual((await data()).plan,catalog.samplePlan);
    await tap("Clear plan"); await tap("Clear all sets");
    assert.deepEqual(await data(),first); await sleep(2770);
    pass("Eight-set sample, verified calendar export and restoration of empty test plan");
    await tap("Discover");await scroll("#feed","down",590); await tap("#makePrint");
    await swipe(300,254+barH,"left",174,.7);
    await tap("Newsprint"); await snap("poster");
    const png=await exported(".png",()=>tap("#printPng"));
    assert.equal(png.toString("ascii",1,4),"PNG");
    assert.ok(png.length>5000 && png.readUInt32BE(16)>260 && png.readUInt32BE(20)>310);
    fs.writeFileSync(path.join(output,"native-print.png"),png);
    await tap("#printBack");await scroll("#feed","up",580);
    pass("Physics drag, newsprint effect and native PNG capture");
}

async function playlist() {
    await tap("Studio");await tap("#playPause");
    try {
        for (let i=0;i<catalog.acts.length;i++) {
            if (i) await tap("#nextTrack");
            const name=catalog.acts[i].song;
            assert.ok((await tree()).includes('"'+name+'"'),"Expected "+name);
            await sleep(450);
            await waitUntil(async()=>await value("#signal")==="Playing");
            const start=await value("#timer");
            await sleep(1200);
            const end=await value("#timer");
            const state=await value("#signal");
            assert.equal(state,"Playing");
            const duration=String(Math.round(catalog.acts[i].cueLength)).padStart(2,"0");
            assert.equal(end.split("/")[1].trim(),"0:"+duration,"Wrong cue length for "+name);
            assert.notEqual(start.split("/")[0],end.split("/")[0],name+" stalled");
            report.playback.push({name,start,end,state});
        }
        // Drive the final cue almost to the end. Crossing its trailing guard
        // must loop that excerpt, not silently fall back to the first song.
        await tap(335,389+barH);
        const atEdge=parseInt((await value("#timer")).split(":")[1],10);
        assert.ok(atEdge>=12,"Seek missed the end of the last cue");
        await sleep(1600);
        const afterLoop=parseInt((await value("#timer")).split(":")[1],10);
        assert.ok(afterLoop<=3 && (await tree()).includes('"'+catalog.acts.at(-1).song+'"'),"Loop changed the selected song");
        report.lastCueLoop={atEdge,afterLoop};
        await tap("#nextTrack"); await sleep(520); await tap("#scopeMode");
        await waitUntil(async()=>await value("#signal")==="Playing");
        await sample("scope"); await snap("scope");
        await tap("#playPause");
        await waitUntil(async()=>await value("#signal")==="Paused");
        await tap("#scopeMode");
        await tap(167,390+barH);
        const cue=await value("#timer");
        await sleep(1210);
        assert.equal(await value("#timer"),cue,"Paused position drifted");
        assert.ok(parseInt(cue.split(":")[1],10)>=4,"Seek did not move");
        pass("All 15 clocks and durations, final cue loop, playlist wrap, scope, seek and pause");
    } finally {
        await tap("Discover");
        if ((await tree()).includes("#closePlayer")) await tap("#closePlayer");
    }
}
async function repositories(){
    await tool("get_network");
    await tap("#openLab");await scroll("#benchScroll","down",380);await tap("Live repositories");
    await waitUntil(async()=>/Live/.test(await value("#repoStatus")),12000);
    const first=await tool("get_network");
    assert.match(first,/200 OK.*api\.github\.com\/orgs\/fuse-open\/repos/);
    await swipe(193,288,"down",204,.45);
    await waitUntil(async()=>/Live/.test(await value("#repoStatus")),12000);
    await sleep(560);
    assert.match(await tool("get_network"),/200 OK.*\/orgs\/fuse-open\/repos/);
    await type("#repoSearch","fuselibs");
    assert.match(await value("#repoStatus"),/1 of /);
    await tap(118,307);
    await sleep(1800);
    assert.match(await tool("get_network"),/200 OK.*\/repos\/fuse-open\/fuselibs\/commits/);
    await tap("#commitBack"); await tap("Saved copy"); await tap(118,307);
    await sleep(500);
    assert.match(await tool("get_network"),/no new requests/i);
    await tap("#commitBack");
    await tap("Discover");
    pass("Live GitHub activity, pull to refresh, search, commits and local-only reopening");
}

async function main(){
    await rpc("initialize",{protocolVersion:"2025-06-18",capabilities:{},clientInfo:{name:"Fuse27 checks",version:"1"}});
    send({method:"notifications/initialized",params:{}});
    const hello=await rpc("tools/list",{});
    assert.ok(hello.tools.some(t=>t.name==="get_stats"));
    await tool("get_log"); // Start each run with a fresh diagnostic cursor.
    const initial=await tree();
    assert.ok(initial.startsWith("Screen 375×667") && initial.includes("#openLab") && !initial.includes("#closePlayer"),
        "Restart a compact desktop preview on Discover before this test.");
    try { const tb=JSON.parse(await tool("inspect_element",{target:"#titleBar"})); barH=Math.round(tb.h||0); } catch {}
    const before=await data();
    assert.ok(!before.reduced && !before.plan.length || !process.argv.includes("--exercise"),
        "Exercise mode needs an empty test plan and Reduce motion off. Existing plans are left alone.");
    await verify(); await snap("discover");
    pass("MCP handshake, app running at 375 × 667 and a clean diagnostic cursor");
    await profile();
    await swipe(290,139+barH,"left",208);
    await tap(145,153+barH);assert.match(await tree(),/Blue Index/);
    await snap("artist");await tap("#artistBack");
    await swipe(74,140+barH,"right",210);
    await tap("#openPass");await tap("Flip pass");await sleep(360);await snap("barcode");
    await tap("Customize");await type("#holder","   "); await tap("Save pass");
    assert.match(await tree(),/#holder/);
    await tap("Cancel");await tap(30,30+barH);
    pass("Swipe gallery, selected artist, 3D pass and invalid-name guard");
    await tap("Lineup");await type("#search","iris silo");
    assert.match(await tree(),/Íris/);
    await type("#search","qzqz");await tap("Clear filters");await tap("Sat 13");await tap("Silo");
    assert.match(await tree(),/Davi K/);assert.doesNotMatch(await tree(),/Vulto/);
    await tap("All stages");await tap("Fri 12");await tap("#timeline");
    await tap("Sat 13");await tap(336,239+barH);assert.match(await value("#showClock"),/^00:/);
    await snap("after-midnight");await tap("#playDay");
    await sleep(320);await swipe(154,230+barH,"right",65);
    const paused=await value("#showClock");await sleep(500);assert.equal(await value("#showClock"),paused);
    await tap("#timelineBack");await tap("Discover");
    pass("Accent folding, no matches, date and stage filters, midnight clock and manual interruption");
    if(process.argv.includes("--exercise")) await exercise();
    if(process.argv.includes("--media")) await playlist();
    await tap("Map");await sample("mapCompact");await snap("map");
    await tap("Water");await tap("#moreZoom");await swipe(155,210+barH,"right",55);
    await tap("#resetZoom");await tap("#reverse");await tap("Reset route");await tap("Discover");
    pass("Map pan, zoom, route reversal and reset");
    if(process.argv.includes("--network")) await repositories();
    await tap("#openLab"); await scroll("#benchScroll","up",1000);await tap("Light show");await tap("250k");await tap("Spiral");
    await sleep(580);await sample("spiral250k");await snap("spiral");
    await tap("#freeze");await swipe(74,169+barH,"right",212);await tap("#enlarge");await snap("expanded");
    await tap("#lightsBack");await tap("Desktop");await sleep(460);
    await tap("Map");await sample("mapDesktop");await tap("Discover");await snap("desktop");
    assert.match(await tree(),/#desktopLab/);
    await tap("#desktopLab");await tap("Compact");await tap("Discover");await sleep(560);
    pass("Particle stress scene, immersive mode and desktop layout");
    await verify();
    assert.deepEqual(await data(),before);
    pass("No binding or runtime errors and user settings preserved");
}
main().then(()=>{report.ok=true;}).catch(async err=>{
    report.ok=false;
    console.error(err.message);
    try {await snap("failure");}catch{}
    process.exitCode=1;
}).finally(()=>{
    report.finished=new Date().toISOString();
    fs.writeFileSync(path.join(output,"run.json"),JSON.stringify(report,null,2));
    console.log("Results in "+output);
    child.stdin.end();
});
