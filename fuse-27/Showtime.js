// A compressed festival day. The slider and the three lanes share one axis.
// Endpoints are inclusive for the axis and exclusive for a performance.
var catalog=require("./Catalog");
var from=16*60, to=25*60, duration=to-from;
function fraction(minutes) { return (minutes-from)/duration; }
function minute(f) { return from + Math.round(Math.min(1,Math.max(0,f))*duration); }
function shows(day,venue) {
    return catalog.acts.filter(function(a){ return a.day===day && a.venue===venue; })
        .sort(function(a,b){return a.start-b.start;});
}
function remaining(mins) {
    return mins<60 ? mins+" min" : Math.floor(mins/60)+"h"+(mins%60?" "+mins%60+"m":"");
}
function stageAt(sets,t) {
    for (var i=0;i<sets.length;i++) {
        var a=sets[i];
        if (t<a.start) return {act:a, live:false, status:"In "+remaining(a.start-t)};
        if (t<a.end) return {act:a, live:true, status:"On now  ·  "+remaining(a.end-t)+" left"};
    }
    return {act:null,live:false,status:"Finished for today"};
}
module.exports={fraction:fraction,minute:minute,duration:duration,shows:shows,stageAt:stageAt};
