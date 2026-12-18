const test=require("node:test");
const assert=require("node:assert/strict");
const {feed}=require("../GitHubFeed");
function fixture(get) {
    const memory=new Map(), updates=[];
    const storage={
        readSync:k=>memory.get(k),
        writeSync:(k,v)=>{memory.set(k,v);return true;}
    };
    const load=feed(storage,get,(rows,note,loading)=>updates.push({rows,note,loading}));
    return {load,updates,memory,storage,last:()=>updates.at(-1)};
}
const reply=rows=>({ok:true,json:async()=>rows});
test("cache mode never starts an HTTP request and stores only display fields",async()=>{
    let calls=0;
    const f=fixture(async()=>{calls++;return reply([{name:"uno",owner:{login:"sample"},stargazers_count:4}]);});
    f.load("",true);
    assert.match(f.last().note,/No copy/);
    assert.equal(calls,0);
    await f.load("",false);
    assert.equal(f.last().note,"Live");
    f.load("",true);
    assert.equal(calls,1);
    assert.equal(f.last().rows[0].name,"uno");
    assert.equal(f.last().rows[0].stars,4);
    assert.equal("owner" in f.last().rows[0],false);
    assert.match(f.last().note,/Saved/);
});
test("a failed live request returns the last known commits for that project",async()=>{
    let times=0;
    const f=fixture(async()=>times++?{ok:false,status:403}:reply([
        {sha:"0123456789",commit:{message:"First line\nDetails",author:{name:"Demo"}}}
    ]));
    await f.load("uno",false);
    await f.load("uno",false);
    assert.match(f.last().note,/HTTP 403 .*Saved/);
    assert.equal(f.last().rows[0].sha,"0123456");
    assert.equal(f.last().rows[0].message,"First line");
    f.load("fuselibs",true);
    assert.equal(f.last().rows.length,0);
    assert.equal(times,2);
});
test("late live responses cannot overwrite a new selection",async()=>{
    let finish;
    const f=fixture(()=>new Promise(resolve=>{finish=resolve;}));
    const first=f.load("",false);
    f.load("",true);
    finish(reply([{name:"stale"}]));
    await first;
    assert.match(f.last().note,/No copy/);
    assert.equal(f.memory.size,0);
    assert.equal(f.updates.length,2);
});
test("damaged or unwritable storage, malformed JSON shapes and network loss are recoverable",async()=>{
    let i=0;
    const f=fixture(async()=>{
        if (++i===1) return reply([{name:"uno"}]);
        if (i===2) return reply({not:"an array"});
        throw new Error("Offline");
    });
    f.storage.readSync=()=>"~corrupt~";
    f.storage.writeSync=()=>false;
    await f.load("",false);
    assert.match(f.last().note,/Couldn’t save/);
    assert.equal(f.last().rows.length,1);
    for(let j=0;j<2;j++){
        await f.load("",false);
        assert.equal(f.last().loading,false);
        assert.match(f.last().note,/Refresh/);
    }
});
