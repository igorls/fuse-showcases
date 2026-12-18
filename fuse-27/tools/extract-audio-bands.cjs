"use strict";

const { execFileSync } = require("child_process");
const fs = require("fs");
const path = require("path");
const catalog = require("../Catalog.js");

const DEMO_DIR = path.resolve(__dirname, "..");
const INPUT_MP4 = path.join(DEMO_DIR, "Music", "Fuse27.mp4");
const OUTPUT_BANDS = path.join(DEMO_DIR, "Music", "Fuse27.bands");

const SAMPLE_RATE = 44100;
const FPS = 60;
const HOP = SAMPLE_RATE / FPS; // 735 samples = exact 60 Hz
const FFT_SIZE = 1024;
const HALF_N = FFT_SIZE >> 1;
const CHANNELS = 4;
const MAGIC = 0x46323742;

// Precompute Hann window.
const hann = new Float32Array(FFT_SIZE);
for (let i = 0; i < FFT_SIZE; i++) {
    hann[i] = 0.5 * (1 - Math.cos((2 * Math.PI * i) / (FFT_SIZE - 1)));
}

// Precompute radix-2 FFT bit-reversal and twiddle tables.
const bitRev = new Uint16Array(FFT_SIZE);
const logN = Math.log2(FFT_SIZE);
for (let i = 0; i < FFT_SIZE; i++) {
    let x = i;
    let y = 0;
    for (let b = 0; b < logN; b++) {
        y = (y << 1) | (x & 1);
        x >>= 1;
    }
    bitRev[i] = y;
}

const cosTable = new Float32Array(HALF_N);
const sinTable = new Float32Array(HALF_N);
for (let i = 0; i < HALF_N; i++) {
    const angle = (-2 * Math.PI * i) / FFT_SIZE;
    cosTable[i] = Math.cos(angle);
    sinTable[i] = Math.sin(angle);
}

function fftInPlace(re, im) {
    for (let i = 0; i < FFT_SIZE; i++) {
        const j = bitRev[i];
        if (j > i) {
            let tmp = re[i]; re[i] = re[j]; re[j] = tmp;
            tmp = im[i]; im[i] = im[j]; im[j] = tmp;
        }
    }
    for (let size = 2; size <= FFT_SIZE; size <<= 1) {
        const half = size >> 1;
        const step = FFT_SIZE / size;
        for (let i = 0; i < FFT_SIZE; i += size) {
            for (let k = 0; k < half; k++) {
                const idx = k * step;
                const wr = cosTable[idx];
                const wi = sinTable[idx];
                const l = i + k;
                const r = l + half;
                const tr = wr * re[r] - wi * im[r];
                const ti = wr * im[r] + wi * re[r];
                re[r] = re[l] - tr;
                im[r] = im[l] - ti;
                re[l] += tr;
                im[l] += ti;
            }
        }
    }
}

function percentile(values, p) {
    if (values.length === 0) return 0;
    const sorted = Float32Array.from(values).sort();
    const pos = Math.max(0, Math.min(sorted.length - 1, p * (sorted.length - 1)));
    const lo = Math.floor(pos);
    const hi = Math.min(sorted.length - 1, lo + 1);
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - lo);
}

function clamp01(v) {
    return v <= 0 ? 0 : v >= 1 ? 1 : v;
}

// 1. Decode mono 44.1 kHz float32 PCM via ffmpeg.
const pcmBuf = execFileSync(
    "ffmpeg",
    ["-v", "error", "-i", INPUT_MP4, "-vn", "-ac", "1", "-ar", String(SAMPLE_RATE), "-f", "f32le", "pipe:1"],
    { maxBuffer: 256 * 1024 * 1024 }
);
const samples = new Float32Array(pcmBuf.buffer, pcmBuf.byteOffset, pcmBuf.byteLength >> 2);
const durationSec = samples.length / SAMPLE_RATE;
const frameCount = Math.ceil(samples.length / HOP);

// Bin boundaries (44100 / 1024 = 43.066 Hz/bin).
const hzToBin = (hz) => Math.max(1, Math.min(HALF_N - 1, Math.round((hz * FFT_SIZE) / SAMPLE_RATE)));
const bassStart = 1, bassEnd = hzToBin(160);         // ~43 - 172 Hz (sub-bass & kick)
const midStart = bassEnd, midEnd = hzToBin(2200);    // ~172 - 2196 Hz (bassline & chords)
const trebleStart = midEnd, trebleEnd = hzToBin(14000); // ~2196 - 13996 Hz (hi-hats & air)
const fluxKickEnd = hzToBin(520);
const fluxEnd = hzToBin(3500);

const rawBass = new Float32Array(frameCount);
const rawMid = new Float32Array(frameCount);
const rawTreble = new Float32Array(frameCount);
const rawFlux = new Float32Array(frameCount);
const frameRms = new Float32Array(frameCount);

const re = new Float32Array(FFT_SIZE);
const im = new Float32Array(FFT_SIZE);
const prevLogMag = new Float32Array(fluxEnd + 1);
const invHalf = 1 / HALF_N;

for (let f = 0; f < frameCount; f++) {
    const center = f * HOP;
    const start = center - HALF_N;
    let sqSum = 0;
    for (let i = 0; i < FFT_SIZE; i++) {
        const sIdx = start + i;
        const s = sIdx >= 0 && sIdx < samples.length ? samples[sIdx] : 0;
        sqSum += s * s;
        re[i] = s * hann[i];
        im[i] = 0;
    }
    frameRms[f] = Math.sqrt(sqSum / FFT_SIZE);

    fftInPlace(re, im);

    let bSum = 0;
    for (let k = bassStart; k <= bassEnd; k++) {
        const m = Math.hypot(re[k], im[k]) * invHalf;
        bSum += m * m;
    }
    rawBass[f] = Math.log1p(Math.sqrt(bSum / (bassEnd - bassStart + 1)) * 28);

    let mSum = 0;
    for (let k = midStart; k <= midEnd; k++) {
        const m = Math.hypot(re[k], im[k]) * invHalf;
        mSum += m * m;
    }
    rawMid[f] = Math.log1p(Math.sqrt(mSum / (midEnd - midStart + 1)) * 45);

    let tSum = 0;
    for (let k = trebleStart; k <= trebleEnd; k++) {
        const m = Math.hypot(re[k], im[k]) * invHalf;
        tSum += m * m;
    }
    rawTreble[f] = Math.log1p(Math.sqrt(tSum / (trebleEnd - trebleStart + 1)) * 90);

    // Positive log-spectral flux weighted toward kick/snare transients.
    let flux = 0;
    for (let k = 1; k <= fluxEnd; k++) {
        const m = Math.hypot(re[k], im[k]) * invHalf;
        const lm = Math.log1p(m * 45);
        const diff = lm - prevLogMag[k];
        prevLogMag[k] = lm;
        if (diff > 0) {
            flux += diff * (k <= fluxKickEnd ? 2.2 : 1.0);
        }
    }
    rawFlux[f] = flux;
}

// Local adaptive onset threshold for flux (±15 frames = ±250ms).
const rawBeat = new Float32Array(frameCount);
const fluxWin = 15;
for (let f = 0; f < frameCount; f++) {
    const lo = Math.max(0, f - fluxWin);
    const hi = Math.min(frameCount - 1, f + fluxWin);
    let sum = 0;
    for (let j = lo; j <= hi; j++) sum += rawFlux[j];
    const mean = sum / (hi - lo + 1);
    rawBeat[f] = Math.max(0, rawFlux[f] - mean * 1.15);
}

// 2. Per-cue adaptive normalization using Catalog.js cue boundaries.
const out = Buffer.alloc(8 + frameCount * CHANNELS);
out.writeUInt32LE(MAGIC, 0);
out.writeUInt16LE(FPS, 4);
out.writeUInt16LE(CHANNELS, 6);

const normBands = [
    new Float32Array(frameCount),
    new Float32Array(frameCount),
    new Float32Array(frameCount),
    new Float32Array(frameCount)
];

function normalizeRange(startF, endF) {
    const lo = Math.max(0, startF);
    const hi = Math.min(frameCount, endF);
    if (hi <= lo) return;

    const activeB = [];
    const activeM = [];
    const activeT = [];
    const activeBeat = [];
    for (let f = lo; f < hi; f++) {
        if (frameRms[f] >= 0.002) {
            activeB.push(rawBass[f]);
            activeM.push(rawMid[f]);
            activeT.push(rawTreble[f]);
            if (rawBeat[f] > 0) activeBeat.push(rawBeat[f]);
        }
    }

    const bLo = percentile(activeB, 0.08), bHi = Math.max(percentile(activeB, 0.97), bLo + 1e-4);
    const mLo = percentile(activeM, 0.08), mHi = Math.max(percentile(activeM, 0.97), mLo + 1e-4);
    const tLo = percentile(activeT, 0.08), tHi = Math.max(percentile(activeT, 0.97), tLo + 1e-4);
    const beatHi = Math.max(percentile(activeBeat, 0.96), 1e-4);

    let beatEnv = 0;
    for (let f = lo; f < hi; f++) {
        const gate = clamp01((frameRms[f] - 0.0012) / 0.004);
        const b = Math.pow(clamp01((rawBass[f] - bLo) / (bHi - bLo)), 1.15) * gate;
        const m = Math.pow(clamp01((rawMid[f] - mLo) / (mHi - mLo)), 1.15) * gate;
        const t = Math.pow(clamp01((rawTreble[f] - tLo) / (tHi - tLo)), 1.25) * gate;
        const hit = Math.pow(clamp01(rawBeat[f] / beatHi), 1.15) * gate;
        // Short 2-frame hold/decay so punchy transients are visible across draw frames.
        beatEnv = Math.max(hit, beatEnv * 0.62);

        normBands[0][f] = b;
        normBands[1][f] = m;
        normBands[2][f] = t;
        normBands[3][f] = beatEnv;
    }
}

for (const act of catalog.acts) {
    const startF = Math.floor(act.cueStart * FPS);
    const endF = Math.min(frameCount, Math.ceil((act.cueStart + act.cueSpan) * FPS));
    normalizeRange(startF, endF);
}

// Write packed uint8 frames.
for (let f = 0; f < frameCount; f++) {
    const off = 8 + f * CHANNELS;
    out[off + 0] = Math.round(clamp01(normBands[0][f]) * 255);
    out[off + 1] = Math.round(clamp01(normBands[1][f]) * 255);
    out[off + 2] = Math.round(clamp01(normBands[2][f]) * 255);
    out[off + 3] = Math.round(clamp01(normBands[3][f]) * 255);
}

fs.writeFileSync(OUTPUT_BANDS, out);

console.log(`Decoded ${INPUT_MP4}: ${samples.length} samples (${durationSec.toFixed(2)}s), ${frameCount} frames @ ${FPS} Hz -> ${OUTPUT_BANDS} (${out.length} bytes)`);
console.log("Per-cue band stats (avg / p95 / max):");
for (const act of catalog.acts) {
    const lo = Math.floor(act.cueStart * FPS);
    const hi = Math.min(frameCount, Math.floor((act.cueStart + act.cueLength) * FPS));
    const stats = [0, 1, 2, 3].map((ch) => {
        const slice = normBands[ch].subarray(lo, hi);
        let sum = 0, max = 0;
        for (let i = 0; i < slice.length; i++) {
            sum += slice[i];
            if (slice[i] > max) max = slice[i];
        }
        const avg = sum / Math.max(1, slice.length);
        const p95 = percentile(slice, 0.95);
        return `${avg.toFixed(2)}/${p95.toFixed(2)}/${max.toFixed(2)}`;
    });
    console.log(
        `  ${act.id.padEnd(6)} ${act.song.padEnd(13)} (${String(act.bpm).padStart(3)} BPM, ${act.cueStart.toFixed(1).padStart(5)}s..${(act.cueStart + act.cueLength).toFixed(1).padStart(5)}s)  B=${stats[0]}  M=${stats[1]}  T=${stats[2]}  Beat=${stats[3]}`
    );
}
