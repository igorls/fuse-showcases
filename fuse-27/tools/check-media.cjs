// Decode every frame and sample. Needs only Node and an existing FFmpeg + ffprobe.
const {spawnSync}=require("node:child_process");
const {createHash}=require("node:crypto");
const assert=require("node:assert/strict");
const path=require("node:path");
const {acts}=require("../Catalog");
const hashes=new Set();
function run(cmd,args) {
    const r=spawnSync(cmd,args,{windowsHide:true,maxBuffer:64*1024*1024});
    if (r.error) throw r.error;
    assert.equal(r.status,0,r.stderr.toString());
    return r.stdout;
}
function decode() {
    const file=path.resolve(__dirname,"..",acts[0].audio);
    const probe=JSON.parse(run("ffprobe",["-v","error","-show_streams","-show_format","-of","json",file]));
    const video=probe.streams.find(s=>s.codec_type==="video");
    const audio=probe.streams.find(s=>s.codec_type==="audio");
    assert.equal(video.codec_name,"h264");
    assert.equal(video.width,256);
    assert.equal(video.height,256);
    assert.equal(video.avg_frame_rate,"24/1");
    assert.equal(audio.codec_name,"aac");
    assert.equal(audio.channels,2);
    const duration=acts.reduce((t,a)=>t+a.cueSpan,0);
    assert.ok(Math.abs(Number(probe.format.duration)-duration)<.08);
    const keyframes=run("ffprobe",["-v","error","-select_streams","v:0","-skip_frame","nokey",
        "-show_entries","frame=pts_time","-of","csv=p=0",file]).toString().trim().split(/\r?\n/).map(parseFloat);
    for(const act of acts) assert.ok(keyframes.includes(act.cueStart),"Missing keyframe at "+act.id);
    // A single FFmpeg invocation decodes both streams to EOF and returns signed PCM.
    const pcm=run("ffmpeg",["-v","error","-xerror","-i",file,
        "-map","0:v:0","-f","null","-","-map","0:a:0","-f","s16le","-ac","2","-ar","44100","pipe:1"]);
    assert.ok(Math.abs(pcm.length/176400-duration)<.08);
    console.log(video.nb_frames+" frames, "+duration+" seconds including the cue guards");
    return pcm;
}
const bank=decode();
const byte=t=>Math.round(t*44100)*4;
for (const a of acts) {
    const pcm=bank.subarray(byte(a.cueStart),byte(a.cueStart+a.cueLength));
    const guard=bank.subarray(byte(a.cueStart+a.cueLength+.1),byte(a.cueStart+a.cueSpan-.1));
    assert.ok(guard.length>0 && guard.equals(Buffer.alloc(guard.length)),"Bleed after "+a.id);
    let l=0,r=0,diff=0,peak=0;
    for(let i=0;i<pcm.length;i+=4){
        const x=pcm.readInt16LE(i)/32768,y=pcm.readInt16LE(i+2)/32768;
        l+=x*x; r+=y*y; diff+=(x-y)**2;
        peak=Math.max(peak,Math.abs(x),Math.abs(y));
    }
    assert.ok(Math.min(l,r)*4/pcm.length>.0001 && diff>0,"Silent or identical channels in "+a.id);
    const digest=createHash("sha256").update(pcm).digest("hex");
    assert.ok(!hashes.has(digest),"Duplicate recording "+a.id);
    hashes.add(digest);
    console.log([a.id,a.bpm+" bpm",a.cueLength.toFixed(3)+"s","cue "+a.cueStart+"s",
        "RMS "+(10*Math.log10((l+r)*2/pcm.length)).toFixed(1)+" dBFS",
        "peak "+(20*Math.log10(peak)).toFixed(1)+" dBFS"].join("  /  "));
}
console.log("PASS — "+hashes.size+" distinct stereo tracks, clean cue guards and seekable video.");
