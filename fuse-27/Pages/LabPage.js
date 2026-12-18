var Observable = require("FuseJS/Observable");

var tapCount = Observable(0);
var spinEnabled = Observable(false);
var cornerRadius = Observable(18);

function bumpCounter() {
	tapCount.value = tapCount.value + 1;
	console.log("UX Lab card clicked: " + tapCount.value);
}

module.exports = {
	tapCount: tapCount,
	spinEnabled: spinEnabled,
	cornerRadius: cornerRadius,
	radiusLabel: cornerRadius.map(function(v) { return Math.round(v) + " px"; }),
	scaleLabel: tapCount.map(function(n) { return n === 0 ? "Waiting for interaction..." : "Clicked " + n + (n === 1 ? " time" : " times"); }),
	bumpCounter: bumpCounter
};
