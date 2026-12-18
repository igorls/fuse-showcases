// PRISM Node-Graph & Live GLSL Shader Studio — Node Catalog & 5 Signature Presets.

var DEFAULT_GLSL_CODE = [
    "// Live GLSL ES 1.00 - edits compile in real time",
    "// uTime, uResolution, uMouse, uP0..uP3, sampleIn0",
    "vec4 shade(vec2 uv) {",
    "    vec2 p = (uv - 0.5) * 2.0;",
    "    vec3 src = sampleIn0(uv).rgb;",
    "    float freq = 8.0 + uP0 * 14.0;",
    "    float spd = 1.5 + uP1 * 3.0;",
    "    float r = sin(length(p) * freq - uTime * spd",
    "                  + src.r * 5.0);",
    "    float wave = 0.5 + 0.5 * r;",
    "    float glow = pow(clamp(1.0 - length(p) * 0.65,",
    "                     0.0, 1.0), 1.4);",
    "    vec3 a = vec3(0.06, 0.07, 0.12);",
    "    vec3 b = vec3(0.22, 0.96, 0.72);",
    "    vec3 c = vec3(0.84, 1.00, 0.25);",
    "    vec3 col = mix(a, b, wave * (0.5 + uP2 * 0.5));",
    "    col = mix(col, c, pow(wave, 3.0) * glow",
    "              * (0.4 + uP3 * 0.9));",
    "    return vec4(col + src * 0.25, 1.0);",
    "}"
].join("\n");

var NODE_TYPES = {
    noise: {
        type: "noise",
        title: "Simplex FBM",
        category: "GENERATOR",
        shortTag: "GEN",
        accent: "#38BDF8",
        inputs: [],
        outputs: ["Field"],
        params: [
            { key: "p0", label: "Scale", min: 0.5, max: 12.0, def: 3.5 },
            { key: "p1", label: "Octaves", min: 1.0, max: 6.0, def: 5.0 },
            { key: "p2", label: "Speed", min: 0.0, max: 3.0, def: 0.65 },
            { key: "p3", label: "Ridge", min: 0.0, max: 1.0, def: 0.45 }
        ]
    },
    voronoi: {
        type: "voronoi",
        title: "Voronoi Cellular",
        category: "GENERATOR",
        shortTag: "GEN",
        accent: "#38BDF8",
        inputs: [],
        outputs: ["Cells"],
        params: [
            { key: "p0", label: "Scale", min: 1.0, max: 14.0, def: 5.0 },
            { key: "p1", label: "Jitter", min: 0.0, max: 1.0, def: 0.85 },
            { key: "p2", label: "Speed", min: 0.0, max: 3.0, def: 0.75 },
            { key: "p3", label: "Edge Glow", min: 0.0, max: 1.0, def: 0.60 }
        ]
    },
    warp: {
        type: "warp",
        title: "Domain Warp",
        category: "TRANSFORM",
        shortTag: "XFORM",
        accent: "#C084FC",
        inputs: ["Source", "Field"],
        outputs: ["Warped"],
        params: [
            { key: "p0", label: "Strength", min: 0.0, max: 1.5, def: 0.45 },
            { key: "p1", label: "Frequency", min: 0.5, max: 10.0, def: 3.2 },
            { key: "p2", label: "Speed", min: 0.0, max: 3.0, def: 0.8 },
            { key: "p3", label: "Curl", min: 0.0, max: 1.0, def: 0.55 }
        ]
    },
    kaleido: {
        type: "kaleido",
        title: "Kaleidoscope",
        category: "TRANSFORM",
        shortTag: "XFORM",
        accent: "#C084FC",
        inputs: ["Source"],
        outputs: ["Mirror"],
        params: [
            { key: "p0", label: "Segments", min: 2.0, max: 16.0, def: 6.0 },
            { key: "p1", label: "Rotation", min: 0.0, max: 6.28, def: 0.5 },
            { key: "p2", label: "Zoom", min: 0.4, max: 2.5, def: 1.05 },
            { key: "p3", label: "Spin", min: -2.0, max: 2.0, def: 0.35 }
        ]
    },
    feedback: {
        type: "feedback",
        title: "Temporal Feedback",
        category: "TEMPORAL",
        shortTag: "TEMP",
        accent: "#FB923C",
        inputs: ["Source"],
        outputs: ["Trail"],
        params: [
            { key: "p0", label: "Decay", min: 0.75, max: 0.98, def: 0.93 },
            { key: "p1", label: "Zoom Drift", min: -0.08, max: 0.08, def: 0.025 },
            { key: "p2", label: "Rotate", min: -0.15, max: 0.15, def: 0.03 },
            { key: "p3", label: "Warp Amp", min: 0.0, max: 0.08, def: 0.018 }
        ]
    },
    blend: {
        type: "blend",
        title: "Composite Mix",
        category: "COLOR",
        shortTag: "COLOR",
        accent: "#F472B6",
        inputs: ["Layer A", "Layer B"],
        outputs: ["Mix"],
        params: [
            { key: "p0", label: "Mix", min: 0.0, max: 1.0, def: 0.55 },
            { key: "p1", label: "Mode (0-3)", min: 0.0, max: 3.0, def: 1.0 },
            { key: "p2", label: "Opacity", min: 0.0, max: 1.0, def: 1.0 },
            { key: "p3", label: "Invert", min: 0.0, max: 1.0, def: 0.0 }
        ]
    },
    ramp: {
        type: "ramp",
        title: "Color Ramp",
        category: "COLOR",
        shortTag: "COLOR",
        accent: "#F472B6",
        inputs: ["Luma"],
        outputs: ["Graded"],
        params: [
            { key: "p0", label: "Palette (0-4)", min: 0.0, max: 4.0, def: 1.0 },
            { key: "p1", label: "Hue Shift", min: 0.0, max: 1.0, def: 0.0 },
            { key: "p2", label: "Contrast", min: 0.5, max: 2.2, def: 1.2 },
            { key: "p3", label: "Glow", min: 0.0, max: 1.5, def: 0.55 }
        ]
    },
    fx: {
        type: "fx",
        title: "Chromatic FX",
        category: "POST FX",
        shortTag: "POST",
        accent: "#F472B6",
        inputs: ["Image"],
        outputs: ["Processed"],
        params: [
            { key: "p0", label: "Aberration", min: 0.0, max: 1.0, def: 0.35 },
            { key: "p1", label: "Vignette", min: 0.0, max: 1.0, def: 0.35 },
            { key: "p2", label: "Film Grain", min: 0.0, max: 1.0, def: 0.15 },
            { key: "p3", label: "Bloom", min: 0.0, max: 1.0, def: 0.45 }
        ]
    },
    glsl: {
        type: "glsl",
        title: "Custom GLSL",
        category: "CODE",
        shortTag: "GLSL",
        accent: "#34D399",
        inputs: ["In 0", "In 1"],
        outputs: ["Shader"],
        params: [
            { key: "p0", label: "uP0 Frequency", min: 0.0, max: 1.0, def: 0.5 },
            { key: "p1", label: "uP1 Speed", min: 0.0, max: 1.0, def: 0.45 },
            { key: "p2", label: "uP2 Mix", min: 0.0, max: 1.0, def: 0.7 },
            { key: "p3", label: "uP3 Accent", min: 0.0, max: 1.0, def: 0.75 }
        ],
        defaultCode: DEFAULT_GLSL_CODE
    },
    output: {
        type: "output",
        title: "Final Output",
        category: "OUTPUT",
        shortTag: "OUT",
        accent: "#D7FF3F",
        inputs: ["Final"],
        outputs: [],
        params: [
            { key: "p0", label: "Exposure", min: 0.4, max: 2.0, def: 1.1 },
            { key: "p1", label: "Gamma", min: 0.6, max: 1.6, def: 1.0 },
            { key: "p2", label: "Saturation", min: 0.0, max: 2.0, def: 1.15 },
            { key: "p3", label: "Vignette", min: 0.0, max: 1.0, def: 0.25 }
        ]
    }
};

var SPAWNABLE_TYPES = [
    "noise", "voronoi", "warp", "kaleido", "feedback", "blend", "ramp", "fx", "glsl"
];

var PRESETS = [
    {
        id: "chrome",
        name: "Liquid Chrome",
        selected: "n_warp",
        nodes: [
            { id: "n_noise", type: "noise", title: "Simplex FBM", x: 50, y: 70, p0: 3.4, p1: 5.0, p2: 0.55, p3: 0.52 },
            { id: "n_vor", type: "voronoi", title: "Voronoi Cellular", x: 50, y: 295, p0: 4.6, p1: 0.85, p2: 0.65, p3: 0.72 },
            { id: "n_warp", type: "warp", title: "Domain Warp", x: 300, y: 180, p0: 0.62, p1: 3.6, p2: 0.75, p3: 0.70 },
            { id: "n_ramp", type: "ramp", title: "Liquid Chrome", x: 550, y: 180, p0: 1.0, p1: 0.04, p2: 1.35, p3: 0.65 },
            { id: "n_fx", type: "fx", title: "Chromatic FX", x: 800, y: 180, p0: 0.42, p1: 0.30, p2: 0.12, p3: 0.50 },
            { id: "n_out", type: "output", title: "Final Output", x: 1050, y: 180, p0: 1.12, p1: 0.98, p2: 1.15, p3: 0.20 }
        ],
        edges: [
            { id: "e1", fromNode: "n_noise", fromPort: 0, toNode: "n_warp", toPort: 0 },
            { id: "e2", fromNode: "n_vor", fromPort: 0, toNode: "n_warp", toPort: 1 },
            { id: "e3", fromNode: "n_warp", fromPort: 0, toNode: "n_ramp", toPort: 0 },
            { id: "e4", fromNode: "n_ramp", fromPort: 0, toNode: "n_fx", toPort: 0 },
            { id: "e5", fromNode: "n_fx", fromPort: 0, toNode: "n_out", toPort: 0 }
        ]
    },
    {
        id: "topo",
        name: "Acid Topo",
        selected: "n_kal",
        nodes: [
            { id: "n_noise", type: "noise", title: "Simplex FBM", x: 60, y: 180, p0: 4.5, p1: 5.0, p2: 0.45, p3: 0.85 },
            { id: "n_kal", type: "kaleido", title: "Kaleidoscope", x: 310, y: 180, p0: 8.0, p1: 0.4, p2: 1.1, p3: 0.28 },
            { id: "n_ramp", type: "ramp", title: "Acid Obsidian", x: 560, y: 180, p0: 0.0, p1: 0.0, p2: 1.45, p3: 0.72 },
            { id: "n_fx", type: "fx", title: "Chromatic FX", x: 810, y: 180, p0: 0.32, p1: 0.38, p2: 0.18, p3: 0.52 },
            { id: "n_out", type: "output", title: "Final Output", x: 1060, y: 180, p0: 1.15, p1: 1.0, p2: 1.2, p3: 0.22 }
        ],
        edges: [
            { id: "e1", fromNode: "n_noise", fromPort: 0, toNode: "n_kal", toPort: 0 },
            { id: "e2", fromNode: "n_kal", fromPort: 0, toNode: "n_ramp", toPort: 0 },
            { id: "e3", fromNode: "n_ramp", fromPort: 0, toNode: "n_fx", toPort: 0 },
            { id: "e4", fromNode: "n_fx", fromPort: 0, toNode: "n_out", toPort: 0 }
        ]
    },
    {
        id: "tunnel",
        name: "Feedback Tunnel",
        selected: "n_fb",
        nodes: [
            { id: "n_vor", type: "voronoi", title: "Voronoi Cellular", x: 60, y: 180, p0: 5.2, p1: 0.9, p2: 0.85, p3: 0.82 },
            { id: "n_warp", type: "warp", title: "Domain Warp", x: 310, y: 180, p0: 0.48, p1: 3.0, p2: 0.9, p3: 0.65 },
            { id: "n_fb", type: "feedback", title: "Temporal Feedback", x: 560, y: 180, p0: 0.94, p1: 0.028, p2: 0.032, p3: 0.016 },
            { id: "n_ramp", type: "ramp", title: "Cyber Cyan", x: 810, y: 180, p0: 3.0, p1: 0.02, p2: 1.30, p3: 0.78 },
            { id: "n_out", type: "output", title: "Final Output", x: 1060, y: 180, p0: 1.18, p1: 0.96, p2: 1.25, p3: 0.24 }
        ],
        edges: [
            { id: "e1", fromNode: "n_vor", fromPort: 0, toNode: "n_warp", toPort: 0 },
            { id: "e2", fromNode: "n_warp", fromPort: 0, toNode: "n_fb", toPort: 0 },
            { id: "e3", fromNode: "n_fb", fromPort: 0, toNode: "n_ramp", toPort: 0 },
            { id: "e4", fromNode: "n_ramp", fromPort: 0, toNode: "n_out", toPort: 0 }
        ]
    },
    {
        id: "plasma",
        name: "Plasma Composite",
        selected: "n_blend",
        nodes: [
            { id: "n_noise", type: "noise", title: "Simplex FBM", x: 50, y: 70, p0: 3.8, p1: 5.0, p2: 0.8, p3: 0.4 },
            { id: "n_vor", type: "voronoi", title: "Voronoi Cellular", x: 50, y: 295, p0: 6.2, p1: 0.8, p2: 1.1, p3: 0.75 },
            { id: "n_blend", type: "blend", title: "Composite Mix", x: 300, y: 180, p0: 0.52, p1: 1.0, p2: 1.0, p3: 0.0 },
            { id: "n_kal", type: "kaleido", title: "Kaleidoscope", x: 550, y: 180, p0: 6.0, p1: 0.25, p2: 1.0, p3: 0.42 },
            { id: "n_ramp", type: "ramp", title: "Solar Flare", x: 800, y: 180, p0: 2.0, p1: 0.0, p2: 1.38, p3: 0.80 },
            { id: "n_out", type: "output", title: "Final Output", x: 1050, y: 180, p0: 1.16, p1: 0.98, p2: 1.22, p3: 0.22 }
        ],
        edges: [
            { id: "e1", fromNode: "n_noise", fromPort: 0, toNode: "n_blend", toPort: 0 },
            { id: "e2", fromNode: "n_vor", fromPort: 0, toNode: "n_blend", toPort: 1 },
            { id: "e3", fromNode: "n_blend", fromPort: 0, toNode: "n_kal", toPort: 0 },
            { id: "e4", fromNode: "n_kal", fromPort: 0, toNode: "n_ramp", toPort: 0 },
            { id: "e5", fromNode: "n_ramp", fromPort: 0, toNode: "n_out", toPort: 0 }
        ]
    },
    {
        id: "glsl",
        name: "Custom GLSL Lab",
        selected: "n_glsl",
        nodes: [
            { id: "n_noise", type: "noise", title: "Simplex FBM", x: 70, y: 180, p0: 3.2, p1: 4.0, p2: 0.6, p3: 0.5 },
            { id: "n_glsl", type: "glsl", title: "Custom GLSL", x: 340, y: 180, p0: 0.55, p1: 0.48, p2: 0.72, p3: 0.80, code: DEFAULT_GLSL_CODE },
            { id: "n_fx", type: "fx", title: "Chromatic FX", x: 630, y: 180, p0: 0.36, p1: 0.28, p2: 0.10, p3: 0.48 },
            { id: "n_out", type: "output", title: "Final Output", x: 900, y: 180, p0: 1.10, p1: 1.0, p2: 1.12, p3: 0.18 }
        ],
        edges: [
            { id: "e1", fromNode: "n_noise", fromPort: 0, toNode: "n_glsl", toPort: 0 },
            { id: "e2", fromNode: "n_glsl", fromPort: 0, toNode: "n_fx", toPort: 0 },
            { id: "e3", fromNode: "n_fx", fromPort: 0, toNode: "n_out", toPort: 0 }
        ]
    }
];

module.exports = {
    DEFAULT_GLSL_CODE: DEFAULT_GLSL_CODE,
    NODE_TYPES: NODE_TYPES,
    SPAWNABLE_TYPES: SPAWNABLE_TYPES,
    PRESETS: PRESETS
};
