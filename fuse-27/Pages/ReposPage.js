var O=require("FuseJS/Observable");
var Storage=require("FuseJS/Storage");
var query=O(""), filter=O(0), savedMode=O(false);
var repos=[], displayed=O(), status=O(""), busy=O(false), source="";
var currentYear=String(new Date().getFullYear());
var options=O();
options.replaceAll(["All",currentYear,"Most stars"].map(function(label,i){
    return {name:label,on:filter.map(function(v){return i===v;}),choose:function(){filter.value=i;}};
}));

function show() {
    var q=(query.value||"").toLowerCase().trim();
    var visible=repos.filter(function(r){
        return (filter.value!==1 || r.pushedShort.slice(0,4)===currentYear) &&
            (r.name+" "+r.description).toLowerCase().indexOf(q)>=0;
    });
    if(filter.value===2) visible.sort(function(a,b){return b.stars-a.stars;});
    displayed.replaceAll(visible.map(function(r){
        return {name:r.name,description:r.description,starsLabel:r.starsLabel,pushedShort:r.pushedShort,
            openDetail:function(){
                router.push("detail",{name:r.name,description:r.description,stars:r.stars,
                    defaultBranch:r.defaultBranch,pushedShort:r.pushedShort,offline:savedMode.value});
            }};
    }));
    status.value=(repos.length?visible.length+" of "+repos.length+"   /   ":"")+source;
}
var load=require("GitHubFeed").feed(Storage,fetch,function(rows,note,loading){
    repos=rows;source=note;busy.value=loading;show();
});
function refresh(){
    if (savedMode.value) savedMode.value=false;
    else if (!busy.value) load("",false);
}
query.onValueChanged(module,show);
filter.onValueChanged(module,show);
savedMode.onValueChanged(module,function(v){load("",v);});
module.exports={filters:options,visibleRepos:displayed,searchQuery:query,statusText:status,
    savedMode:savedMode,toggleMode:function(){savedMode.value=!savedMode.value;},
    modeLabel:savedMode.map(function(v){return v?"Go live":"Saved copy";}),
    refreshLabel:busy.combineLatest(savedMode,function(b,off){return off?"Reload":(b?"Updating…":"Refresh");}),
    refresh:function(){if(savedMode.value) load("",true); else refresh();},
    pull:function(){if(savedMode.value) load("",true); else refresh();}
};
