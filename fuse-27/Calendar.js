// Local calendar export for the fictional weekend. The show clock is UTC-03.
function utc(ts) { return new Date(ts).toISOString().replace(/[-:]/g,"").slice(0,15)+"Z"; }
function escapeText(value) {
    return value.replace(/\\/g,"\\\\").replace(/\r?\n/g,"\\n").replace(/[,;]/g,"\\$&");
}
function render(items,now) {
    var lines=["BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//FUSE 27//Demo weekender//EN","CALSCALE:GREGORIAN"];
    items.forEach(function(a) {
        var day=Date.UTC(2027,2,12+a.day,3);
        lines.push("BEGIN:VEVENT","UID:"+a.id+"@fuse27.invalid","DTSTAMP:"+utc(now),
            "DTSTART:"+utc(day+a.start*60000),"DTEND:"+utc(day+a.end*60000),
            "SUMMARY:"+escapeText("FUSE 27 demo - "+a.name),
            "LOCATION:"+escapeText(a.stage+", São Paulo"),
            "DESCRIPTION:Fictional festival demo. Not a ticket.","END:VEVENT");
    });
    return lines.concat(["END:VCALENDAR",""]).join("\r\n");
}
module.exports={render:render};
