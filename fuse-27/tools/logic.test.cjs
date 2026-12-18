// Run with node --test tools/logic.test.cjs. No package installation or network.
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {acts,days,places,clock} = require("../Catalog");
const plan = require("../Plan");
const graph = require("../Walkways");
const calendar = require("../Calendar");
const barcode = require("../PassCode");
const axis = require("../Showtime");
const ids = arr => arr.map(a=>a.id);

test("15 artists, original art and local media resolve to real files",()=>{
    assert.equal(acts.length,15);
    assert.equal(new Set(ids(acts)).size,15);
    assert.equal(new Set(acts.map(a=>a.audio)).size,1);
    assert.equal(new Set(acts.map(a=>a.cueStart)).size,15);
    assert.equal(new Set(acts.map(a=>a.song)).size,15);
    assert.deepEqual(acts.filter(a=>a.tile>=0).map(a=>a.tile),Array.from({length:12},(_,i)=>i));
    days.forEach((d,i)=>{
        assert.equal(acts.filter(a=>a.day===i).length,5);
        assert.equal(new Date(Date.UTC(2027,2,12+i)).toISOString().slice(0,10).replace(/-/g,""),d.iso);
    });
    acts.forEach((a,i)=>{
        assert.equal(a.index,i);
        assert.equal(a.cueStart,i ? acts[i-1].cueStart+acts[i-1].cueSpan : 0);
        assert.equal(a.cueStart*2,Math.trunc(a.cueStart*2));
        assert.ok(Math.abs(a.cueLength-1920/a.bpm)<1/44100);
        assert.ok(a.cueSpan-a.cueLength>=.4-1e-6);
        assert.equal(a.stage,places[a.venue].name);
        assert.ok(a.start>=960 && a.end<=1500 && a.end>a.start);
        assert.equal(a.time,clock(a.start));
        assert.equal(a.finish,clock(a.end));
        for (const f of [a.cover,a.audio]) assert.ok(fs.statSync(path.resolve(__dirname,"..",f)).size>4096);
    });
});

test("all-day search folds accents and applies each word, date and stage",()=>{
    assert.deepEqual(ids(plan.search(" IRis    silO ",-1,-1)),["iris"]);
    assert.equal(plan.search("tUNel",-1,-1).length,5);
    assert.deepEqual(ids(plan.search("patio",1,1)),["noa"]);
    assert.deepEqual(ids(plan.search("house",0,2)),["bento"]);
    assert.deepEqual(ids(plan.search("sao",0,0)),["luma"]);
    assert.deepEqual(ids(plan.search("nothing here",-1,-1)),[]);
    assert.deepEqual(ids(plan.search("",0,-1)),["sol","nico","iris","bento","luma"]);
});

test("half-open overlaps, touching sets, next-day spill and replacement",()=>{
    const late = plan.act("lia"), following = {start:30, end:120, day:2};
    assert.ok(plan.overlaps(late,following));
    assert.ok(plan.overlaps(following,late));
    assert.equal(plan.overlaps(late,{...following,start:60}),false);
    assert.equal(plan.overlaps(late,{...following,day:0}),false);
    const saved = plan.restore(["bogus","sol","sol",null,"bento","luma","davi","iris"]);
    assert.deepEqual(ids(saved),["sol","iris","bento","davi"]);
    assert.deepEqual(ids(plan.conflicts(saved,plan.act("luma"))),["bento"]);
    const changed = plan.add(saved,plan.act("luma"));
    assert.deepEqual(ids(changed),["sol","iris","luma","davi"]);
    assert.deepEqual(ids(saved),["sol","iris","bento","davi"]);
    assert.equal(plan.minutes(changed),345);
    for (const invalid of [undefined,null,{},23,"luma"]) assert.deepEqual(plan.restore(invalid),[]);
});

test("every one of 32,768 selections restores deterministically with no duplicates or overlaps",()=>{
    for(let mask=0;mask<1<<acts.length;mask++){
        const candidates=acts.filter((_,i)=>mask&(1<<i));
        const result=plan.restore(ids(candidates));
        assert.equal(new Set(ids(result)).size,result.length);
        for (let i=1;i<result.length;i++){
            const a=result[i-1], b=result[i];
            assert.ok(a.day*1440+a.end<=b.day*1440+b.start);
        }
        for (const a of candidates) assert.ok(result.includes(a) || plan.conflicts(result,a).length);
        assert.deepEqual(ids(plan.restore(ids(result))),ids(result));
    }
});

test("all 36 walking routes are reachable, symmetric and start and end at their pins",()=>{
    const pin=i=>[Math.round(places[i].x*360),Math.round(places[i].y*320)].join(" ");
    const links=graph.lanes.slice("M0 0L0 0Z ".length).split(" M").map(s=>s.replace(/^M/,"").split("L"));
    for (const [i,a] of places.entries()) for (const [j,b] of places.entries()){
        const w=graph.walk(i,j), reverse=graph.walk(j,i);
        const route=w.path.slice("M0 0L0 0Z M".length).split("L");
        assert.equal(w.from,a.name);
        assert.equal(w.to,b.name);
        assert.equal(route[0],pin(i));
        assert.equal(route.at(-1),pin(j));
        for (let k=1;k<route.length;k++){
            assert.ok(links.some(edge=>edge.includes(route[k]) && edge.includes(route[k-1])));
        }
        assert.equal(w.metres,reverse.metres);
        assert.equal(w.minutes,Math.ceil(w.metres/70));
        assert.equal(w.metres>0,i!==j);
        for (let k=0;k<places.length;k++) assert.ok(w.metres<=graph.walk(i,k).metres+graph.walk(k,j).metres+1);
    }
    assert.equal(graph.walk(3,0).metres,502);
    assert.throws(()=>graph.walk(-1,0),/Unknown venue/);
});

test("the stage clock agrees with the schedule at every minute, including 00:00 and 01:00",()=>{
    for (let day=0;day<3;day++) for(let stage=0;stage<3;stage++){
        const sets=axis.shows(day,stage);
        for(let t=960;t<=1500;t++){
            assert.equal(axis.minute(axis.fraction(t)),t);
            const now=axis.stageAt(sets,t);
            const running=sets.filter(a=>t>=a.start && t<a.end);
            assert.ok(running.length<=1);
            assert.equal(now.live,running.length===1);
            assert.equal(now.act,sets.find(a=>t<a.end)||null);
        }
    }
    assert.equal(clock(axis.minute(-.5)),"16:00");
    assert.equal(clock(axis.minute(1.5)),"01:00");
    assert.equal(axis.stageAt(axis.shows(1,2),1440).act.id,"lia");
});

test("calendar uses UTC, escaped place names, stable event IDs, CRLF and midnight rollover",()=>{
    const ics=calendar.render(plan.restore(["lia","sol"]),0);
    assert.equal(ics.replace(/\r\n/g,"").includes("\n"),false);
    assert.ok(ics.startsWith("BEGIN:VCALENDAR\r\nVERSION:2.0\r\n"));
    assert.ok(ics.endsWith("END:VCALENDAR\r\n"));
    assert.equal((ics.match(/BEGIN:VEVENT/g)||[]).length,2);
    assert.equal((ics.match(/END:VEVENT/g)||[]).length,2);
    for (const t of ["UID:lia@fuse27.invalid","DTSTART:20270314T023000Z","DTEND:20270314T040000Z",
            "LOCATION:Pátio\\, São Paulo","DTSTAMP:19700101T000000Z"]) assert.ok(ics.includes(t));
    assert.ok(calendar.render([{...acts[0],name:"x;\n,y"}],0).includes("x\\;\\n\\,y"));
    for(const line of calendar.render(acts,0).split("\r\n")) assert.ok(Buffer.byteLength(line)<=75);
});

test("local pass serials are stable eight-digit strings with ten five-bar symbols",()=>{
    const a=barcode.serial("Ana Silva");
    assert.equal(a,barcode.serial("Ana Silva"));
    assert.notEqual(a,barcode.serial("Íris"));
    for (const name of ["Guest","Li","Íris","Leo","Silva","Ana Silva","アルバム"]){
        const serial=barcode.serial(name);
        assert.match(serial,/^27\d{6}$/);
        const bars=Array.from(barcode.code(serial).matchAll(/M(\d+) 0H(\d+)V25H\1Z/g));
        assert.equal(bars.length,50);
        assert.equal(Number(bars.at(-1)[2]),159);
        for (const b of bars) assert.ok([1,3].includes(b[2]-b[1]));
    }
});
