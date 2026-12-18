// A demo-only numeric Code 39. The serial is derived locally and never grants entry.
var bars = ["nnnwwnwnn","wnnwnnnnw","nnwwnnnnw","wnwwnnnnn","nnnwwnnnw",
    "wnnwwnnnn","nnwwwnnnn","nnnwnnwnw","wnnwnnwnn","nnwwnnwnn"];
function serial(name) {
    var h=27;
    for(var i=0;i<name.length;i++) h=(h*131+name.charCodeAt(i))%1000000;
    return "27"+("000000"+h).slice(-6);
}
function code(value) {
    var text="*"+value+"*", path="", x=0;
    for(var i=0;i<text.length;i++) {
        var stripe=text[i]==="*"?"nwnnwnwnn":bars[Number(text[i])];
        for(var j=0;j<stripe.length;j++){
            var n=stripe[j]==="w"?3:1;
            if(j%2===0) path+="M"+x+" 0H"+(x+n)+"V25H"+x+"Z";
            x+=n;
        }
        x++;
    }
    return path;
}
module.exports={serial:serial,code:code};
