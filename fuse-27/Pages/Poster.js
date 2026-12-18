// capture() renders this panel into a local file, independently of the surrounding toolbar.
var Observable = require("FuseJS/Observable");
var fs = require("FuseJS/FileSystem");
var busy = Observable(false);
var result = Observable("");
var mode = Observable(1);
var mix = Observable(.9);
var styles = Observable();
styles.replaceAll(["Photo","Duotone","Newsprint"].map(function(name,i){
    return { name:name, on:mode.map(function(m){return m===i;}),
        choose:function(){mode.value=i;} };
}));
function fail() {
    busy.value=false;
    result.value="Couldn’t save the print. Check local storage and try again.";
}
function savePrint() {
    if (busy.value) return;
    busy.value=true;
    result.value="";
    try {
        printFrame.capture().then(function(tmp) {
            var file=fs.dataDirectory+"/Fuse27-Poster-"+Date.now()+".png";
            return fs.move(tmp,file).then(function(){
                busy.value=false;
                result.value="Poster saved to "+file;
            });
        }).catch(fail);
    } catch(e) { fail(); }
}
module.exports={
    styles:styles, dotScreen:mode.map(function(m){return m===2;}),
    duotone:mode.map(function(m){return m!==0;}),
    mix:mix, mixLabel:mix.map(function(v){return Math.round(v*100)+"%";}),
    savePrint:savePrint, exportLabel:busy.map(function(b){return b?"Saving…":"Save PNG";}),
    hasPrint:result.map(function(s){return !!s;}), printResult:result
};
