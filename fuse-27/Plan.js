// Pure festival logic shared by FuseJS and the local tests.
var catalog = require("./Catalog");
var acts = catalog.acts;
function act(id) {
    for (var i = 0; i < acts.length; i++) if (acts[i].id === id) return acts[i];
    return null;
}
function compare(a, b) { return a.day - b.day || a.start - b.start || a.index - b.index; }
function overlaps(a, b) {
    var delta = (a.day - b.day) * 1440;
    return a.start + delta < b.end && b.start < a.end + delta;
}
function conflicts(plan, next) {
    return plan.filter(function(item) { return item.id !== next.id && overlaps(item, next); });
}
function add(plan, next) {
    return plan.filter(function(item) { return !overlaps(item, next); }).concat([next]).sort(compare);
}
function restore(ids) {
    var plan = [];
    if (Array.isArray(ids)) ids.forEach(function(id) {
        var item = act(id);
        if (item && !conflicts(plan, item).length) plan = add(plan, item);
    });
    return plan;
}
function plain(s) {
    return (s || "").toLowerCase().replace(/[ãáàâ]/g,"a").replace(/[êéè]/g,"e")
        .replace(/[îí]/g,"i").replace(/[õóô]/g,"o").replace(/[úü]/g,"u").replace(/ç/g,"c");
}
function search(q, day, venue) {
    var terms = plain(q).trim().split(/\s+/);
    return acts.filter(function(a) {
        var hay = plain([a.name,a.stage,a.city,a.genre,a.song,catalog.days[a.day].title,a.time].join(" "));
        return (day < 0 || day === a.day) && (venue < 0 || venue === a.venue) &&
            terms.every(function(s) { return hay.indexOf(s) !== -1; });
    }).sort(compare);
}
function minutes(plan) {
    return plan.reduce(function(n, a) { return n+a.end-a.start; }, 0);
}
module.exports = { act:act, compare:compare, overlaps:overlaps, conflicts:conflicts, add:add,
    restore:restore, search:search, minutes:minutes };
