var Observable = require("FuseJS/Observable");

var liveSize = Observable(18);
var liveSpacing = Observable(4);

module.exports = {
	liveSize: liveSize,
	liveSpacing: liveSpacing,
	liveSizeLabel: liveSize.map(function(v) { return Math.round(v) + " pt"; }),
	liveSpacingLabel: liveSpacing.map(function(v) { return Math.round(v) + " pt"; }),
	specimenMeta: liveSize.combineLatest(liveSpacing, function(sz, sp) {
		return Math.round(sz) + "pt / +" + Math.round(sp) + "pt";
	})
};
