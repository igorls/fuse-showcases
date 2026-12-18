// Public GitHub metadata only. Keep one compact snapshot per endpoint in
// app storage. A generation number protects the UI from out-of-order replies.
function repository(r) {
    if (!r || !/^[a-zA-Z0-9_.-]+$/.test(r.name)) throw new Error("Invalid repository");
    return {
        name:r.name, description:r.description || "No description",
        stars:r.stargazers_count || 0, starsLabel:"★ "+(r.stargazers_count || 0),
        pushedShort:r.pushed_at ? r.pushed_at.slice(0,10) : "Unknown",
        defaultBranch:r.default_branch || "main"
    };
}
function commit(c) {
    var m=c.commit || {}, a=m.author || {};
    return {sha:(c.sha||"").slice(0,7), message:(m.message||"").split("\n")[0],
        author:(c.author && c.author.login) || a.name || "Unknown",date:(a.date||"").slice(0,10)};
}
function feed(storage,request,receive) {
    var latest=0;
    return function(repo,offline) {
        var serial=++latest;
        var key="fuse-27-github-v1-"+(repo ? "commits-"+repo : "org")+".json";
        var cached;
        try {
            cached=JSON.parse(storage.readSync(key)||"null");
            if (!cached || !Array.isArray(cached.rows) || !cached.at) cached=null;
        } catch(e) { cached=null; }
        var fallback=cached ? cached.rows : [];
        var date=cached ? cached.at.slice(0,16).replace("T"," ")+" UTC" : "";
        if (offline) {
            receive(fallback,cached ? "Saved "+date : "No copy saved. Go live to fetch one.",false);
            return;
        }
        receive(fallback,cached ? "Updating saved data…" : "Contacting GitHub…",true);
        var suffix=repo ? "/repos/fuse-open/"+encodeURIComponent(repo)+"/commits?per_page=10" :
            "/orgs/fuse-open/repos?sort=pushed&direction=desc&per_page=15";
        return request("https://api.github.com"+suffix, {
            headers:{"User-Agent":"Fuse27-Demo","Accept":"application/vnd.github+json"}
        }).then(function(res) {
            if (!res.ok) throw new Error("HTTP "+res.status);
            return res.json();
        }).then(function(data) {
            if(serial!==latest) return;
            if (!Array.isArray(data)) throw new Error("Unexpected reply");
            var rows=data.map(repo ? commit : repository), saved=true;
            try {
                saved=storage.writeSync(key,JSON.stringify({at:new Date().toISOString(),rows:rows}))!==false;
            } catch(e) { saved=false; }
            receive(rows,saved ? "Live" : "Live · Couldn’t save a copy",false);
        }).catch(function(err){
            if(serial!==latest) return;
            var reason=/HTTP [0-9]+/.test(err.message) ? err.message : "Couldn’t reach GitHub";
            receive(fallback,reason+(cached ? " · Saved "+date : " · Try Refresh"),false);
        });
    };
}
module.exports={feed:feed};
