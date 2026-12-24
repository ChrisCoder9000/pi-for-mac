const vm = require("node:vm"), fs = require("node:fs"), path=process.argv[2];
const script = fs.readFileSync(path+"/content.js","utf8");
const text = s=>({nodeType:3, length:s.length, substringData:(start,count)=>s.slice(start,start+count)});
function el(tagName, attrs, ...children) {
  children.forEach((v,i)=>{v.nextSibling=children[i+1]});
  return {nodeType:1, tagName, firstChild:children[0], hasAttribute:k=>k in attrs, getAttribute:k=>attrs[k],
        style:{display:attrs.display||"block",visibility:attrs.visibility||"visible"}, value:attrs.value};
}
const selection="FOREGROUND-DELTA contains the selected sentence shown on this page.";
const target = el("MAIN",{},
  el("P",{},text(selection)),
  el("INPUT",{type:"password",value:"PASSWORD-MARKER"},text("PASSWORD-MARKER")),
  el("TEXTAREA",{value:"FORM-MARKER"},text("FORM-MARKER")),
  el("DIV",{display:"none"},text("DISPLAY-MARKER")),
  el("P",{hidden:""},text("HIDDEN-MARKER")),
  el("SPAN",{"aria-hidden":"true"},text("ARIA-MARKER")),
  el("P",{visibility:"hidden"},text("VISIBILITY-MARKER")),
  el("IFRAME",{},text("FRAME-MARKER")),
  el("P",{},text("VISIBLE-ARTICLE.")),el("P",{},text("Visible long text. ".repeat(1200)+"TRUNCATED-MARKER")));
const background = el("MAIN",{},text("BACKGROUND-MARKER is a private page of background text that must not be used by a different tab."));
for(const [id,body] of [["visible",target],["background",background]]) {
  const document = {body, contentType:"text/html", URL:"https://synthetic.example/"+id,title:id};
  const value = vm.runInNewContext(script,{document,getSelection:()=>({toString:()=>selection}),getComputedStyle:n=>n.style},{timeout:2000});
  fs.writeFileSync(path+"/"+id+".json",JSON.stringify({result:{value}}));
}
