var O=require("FuseJS/Observable");
var Storage=require("FuseJS/Storage");
var cachedOnly=O(false);
var repo=this.Parameter, commits=O(), status=O(""), busy=O(false), current;
var load=require("GitHubFeed").feed(Storage,fetch,function(rows,note,loading){
    commits.replaceAll(rows);
    busy.value=loading;
    status.value=(rows.length?rows.length+" commits   /   ":"")+note;
});
repo.onValueChanged(module,function(r){
    if(!r || !r.name) return;
    current=r;
    cachedOnly.value=r.offline;
    load(r.name,r.offline);
});
module.exports={
    repoName:repo.map(function(r){return r?"fuse-open/"+r.name:"";}),
    repoDesc:repo.map(function(r){return r?r.description:"";}),
    metaText:repo.map(function(r){return r?"★ "+r.stars+"   /   "+r.defaultBranch+"   /   "+r.pushedShort:"";}),
    commits:commits, statusText:status, goBack:function(){router.goBack();},
    refreshLabel:busy.combineLatest(cachedOnly,function(b,off){return b?"Updating…":(off?"Go live":"Refresh");}),
    refresh:function(){if(current && !busy.value) {cachedOnly.value=false;load(current.name,false);}}
};
