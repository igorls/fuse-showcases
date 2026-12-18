// Coordinates are shared by the printed site plan, pins and walking graph.
// The first six vertices are catalog places. Others are walkable junctions.
var places = require("./Catalog").places;
var nodes = places.map(function(p){return [Math.round(p.x*360),Math.round(p.y*320)];})
    .concat([[97,131],[180,131],[180,205],[252,205],[180,79],[96,205],[180,253],[252,79]]);
var links = [[0,6],[0,10],[1,7],[1,9],[1,13],[2,8],[2,11],[3,12],[4,9],[4,12],
    [5,13],[5,10],[6,7],[6,11],[7,8],[7,10],[8,12],[8,9],[10,13]];
var edges = nodes.map(function(){return [];});
links.forEach(function(pair) {
    var a=pair[0],b=pair[1],dx=nodes[b][0]-nodes[a][0],dy=nodes[b][1]-nodes[a][1];
    var length = Math.sqrt(dx*dx+dy*dy);
    edges[a].push([b,length]); edges[b].push([a,length]);
});
function point(i) { return nodes[i].join(" "); }
var anchor="M0 0L0 0Z ";
var lanes=anchor+links.map(function(pair){return "M"+point(pair[0])+"L"+point(pair[1]);}).join(" ");
function walk(from,to) {
    if (!places[from] || !places[to]) throw new Error("Unknown venue");
    var dist=nodes.map(function(){return Infinity;}), prev=[], seen=[];
    dist[from]=0;
    while (!seen[to]) {
        var u=-1, best=Infinity;
        for(var i=0;i<nodes.length;i++) if(!seen[i] && dist[i]<best) { u=i;best=dist[i]; }
        if(u<0) throw new Error("Disconnected paths");
        seen[u]=true;
        edges[u].forEach(function(edge) {
            var v=edge[0],d=dist[u]+edge[1];
            if(d<dist[v]) { dist[v]=d;prev[v]=u; }
        });
    }
    var path=[to];
    while(path[0]!==from) path.unshift(prev[path[0]]);
    // Fictional site scale. The estimate assumes 70 metres a minute.
    var metres=Math.round(dist[to]*1.7);
    return { path:anchor+"M"+path.map(point).join("L"), minutes:Math.ceil(metres/70), metres:metres,
             from:places[from].name, to:places[to].name };
}
module.exports={walk:walk,lanes:lanes};
