// Original eight-bar loops for the FUSE / 27 demo. No samples or network access.
// Run "node tools/render-music.cjs" with FFmpeg on PATH to regenerate.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const { acts } = require("../Catalog");
const root = path.resolve(__dirname, "..");
const rate = 44100;
const tau = Math.PI * 2;
const { exp, sin, tanh, floor, min, max } = Math;
const hz = n => 440 * 2 ** ((n-69)/12);
const progressions = [
    [[0,3,7,14],[-4,0,3,7],[-2,2,5,12],[-5,0,3,10]],
    [[0,3,7,10],[-2,2,5,12],[-4,0,3,7],[-2,2,5,10]],
    [[0,4,7,11],[-3,0,4,7],[-7,0,4,9],[-5,-1,2,7]],
    [[0,3,7,10],[-5,-2,2,5],[-7,-4,0,5],[-9,-5,-2,2]]
];
const kicks = [[0,4,8,12],[0,3,7,10,14],[0,6,8,11],[0,4,8,12,15],[0,7,10],[0,3,6,10,13]];
const patterns = [
    [0,3,6,10,12,14],[0,2,5,8,11,14],[0,4,7,9,12,15],
    [2,6,10,12,15],[0,7,12],[3,6,8,11,15]
];
// Root MIDI, chord sequence, drum pattern, melodic pattern, FM index and swing.
const scores = [
    [41,0,0,0,1.3,0], [38,1,1,1,3.9,.11], [44,2,0,2,2.2,0],
    [43,2,0,3,.75,.16], [36,1,4,4,1.5,.25], [40,2,2,4,.4,.1],
    [37,3,0,3,1,.19], [42,0,4,4,.6,.03], [45,1,1,2,2.8,.21],
    [39,3,3,1,4.9,.02], [38,2,0,2,.8,.16], [42,2,0,3,1.3,.2],
    [36,1,5,1,3.6,.05], [43,3,5,5,2.8,.14], [40,0,0,3,1.6,.13]
];
function render(act) {
    const [rootNote, prog, kit, pat, index, swing] = scores[act.index];
    const beat = rate * 60 / act.bpm, step = beat / 4;
    const n = Math.round(beat * 32);
    const l = new Float32Array(n), r = new Float32Array(n), drum = new Float32Array(n);
    let seed = 14371 * (act.index + 1);
    function noise() { seed = Math.imul(1664525,seed) + 1013904223 | 0; return seed / 2147483648; }
    function note(when, seconds, pan, source) {
        const start = Math.round(when * step);
        for (let j=0; j<rate*seconds; j++) {
            const i = (start+j) % n;
            const v = source(j/rate) * min(1, (seconds - j/rate)*100);
            l[i] += v*(1-pan); r[i] += v*(1+pan);
        }
    }
    for (let bar=0; bar<8; bar++) {
        const chord = progressions[prog][bar%4];
        const kick = kicks[kit];
        const opening = bar<4, gap = bar===3 || bar===7;
        const base = 16*bar;
        for (const k of kick) {
            if (gap && k>=12) continue;
            for (let j=0;j<rate*.46;j++) {
                const t=j/rate;
                drum[(Math.round((base+k)*step)+j)%n] += .72 * (1-exp(-1200*t))*exp(-10*t)*
                    sin(tau*((48+act.index%7)*t + 2.8*(1-exp(-67*t)))) + noise()*.09*exp(-340*t);
            }
        }
        for (const k of (kit===4 ? [8] : [4,12])) {
            let prev=0, lp=0;
            note(base+k+.025,.28,0,t=>{
                const white = noise(); lp=.45*lp+.55*(white-prev); prev=white;
                return .26*lp*(exp(-22*t)+(t<.026 ? exp(-200*(t%.009)) : 0))+.105*exp(-26*t)*sin(t*tau*205);
            });
        }
        for (let s=0;s<16;s++) {
            if (s%2===1 && (opening || noise()<-.1)) continue;
            const off=s%4===2, tail=off ? 24 : 82;
            let last = 0;
            note(base+s+(s%2 ? swing : 0),.195,noise()*.42,t=>{
                const w=noise(), high=w-last; last=w;
                return high*(off ? .053 : .018)*exp(-t*tail);
            });
        }
        // Wide, softly detuned pad over the two-bar bass response.
        chord.forEach((interval,j)=>{
            const f=hz(rootNote+12+interval), phase=noise()*tau;
            note(base,beat*4.75/rate,(j%2 ? .49 : -.49),t=>{
                const sustain=1-exp(-t*9), release=max(0,t-beat*3.5/rate);
                return .045*sustain*exp(-release*6)*
                   (sin(tau*t*f+phase)+.7*sin(tau*t*f*1.004)+.25*sin(tau*t*f*2));
            });
        });
        const bass = kit===0 ? [2,6,9.5,10.75,14] : [0,3.5,6,9,11.5,14];
        bass.forEach((s,j)=>{
            const f = hz(rootNote+chord[0]+(j===4 && bar%2 ? 7 : 0));
            note(base+s,step*(j===2 ? 1.1 : 1.85)/rate,0,t=>{
                const p=f*t*tau;
                return .26*(1-exp(-180*t))*exp(-3*t)*tanh(1.25*sin(p)+.3*sin(p*2)+.16*sin(p*3)*exp(-10*t));
            });
        });
        patterns[pat].forEach((s,j)=>{
            const degree=([0,2,1,3,1,2,3,0][(j+(bar%2)*2+act.index)%8]);
            const f=hz(rootNote+24+chord[degree]+(!opening && (j%3===0) ? 12 : 0));
            const mod=(1+act.index%3)*f*tau;
            const bright=gap ? .7 : 1;
            note(base+s+(s%2 ? swing : 0),.88, .34*sin(bar+j*1.5),t=>{
                const a=(1-exp(-t*180))*exp(-t*(5+pat));
                return .135*a*(sin(f*tau*t+index*bright*exp(-t*14)*sin(t*mod))+.18*sin(f*tau*1.998*t));
            });
        });
        if (gap) {
            let low=0;
            note(base+8,8*step/rate,.2,t=>{
                low=.85*low+.15*noise();
                return .095*low*t*t;
            });
        }
    }
    const pcm=Buffer.alloc(n*4), echo=Math.round(beat*.75);
    for (let i=0;i<n;i++) {
        const d1=(i+n-echo)%n, d2=(i+n-2*echo)%n;
        const pump=1-.51*min(1,Math.abs(drum[i])*1.5);
        for (let c=0;c<2;c++) {
            const a=c?r:l, b=c?l:r;
            const v=drum[i]+pump*(a[i]+.24*b[d1]+.11*a[d2]);
            const edge = min(1,i/70,(n-i-1)/460);
            pcm.writeInt16LE(Math.round(26700*tanh(v*1.3)*edge),4*i+2*c);
        }
    }
    return pcm;
}
// A single decoder stays open for the entire set. Each cue starts on a keyframe.
// The delay below affects the XY visualization only. The original stereo waves
// feed the AAC encoder directly. Space after each cue guards against slow frames.
const buffers=[];
for(const a of acts) {
    const pcm=render(a);
    const frames=Math.round(a.cueLength*rate);
    if(pcm.length!==frames*4) throw new Error("Bad cue duration for "+a.id);
    const pad=Math.round(a.cueSpan*rate)-frames;
    buffers.push(pcm, Buffer.alloc(pad*4));
}
const dest=path.join(root,"Music","Fuse27.mp4");
const staging=path.join(root,"build","audio-master.mp4");
fs.mkdirSync(path.dirname(dest),{recursive:true});
fs.mkdirSync(path.dirname(staging),{recursive:true});
const result=spawnSync("ffmpeg",["-hide_banner","-loglevel","error","-y","-f","s16le","-ar",String(rate),"-ac","2",
    "-i","pipe:0","-filter_complex",
    "[0:a]adelay=0|9,avectorscope=s=256x256:r=24:draw=aaline:scale=sqrt:zoom=1.05:rc=51:gc=200:bc=17:rf=32:gf=17:bf=22,"+
    "format=yuv420p,hue=h=10*t:s=1.35[v]",
    "-map","[v]","-map","0:a","-t",String(acts.reduce((t,a)=>t+a.cueSpan,0)),
    "-fps_mode","cfr","-r","24","-c:v","libx264","-threads","3","-g","12","-keyint_min","12","-sc_threshold","0",
    "-preset","fast","-crf","26","-c:a","aac","-b:a","144k","-movflags","+faststart",staging],
    {input:Buffer.concat(buffers),windowsHide:true,timeout:180000});
if (result.error || result.status!==0) throw result.error || new Error(result.stderr.toString());
fs.renameSync(staging,dest);
console.log(dest,fs.statSync(dest).size,"bytes",acts.length,"cues");
