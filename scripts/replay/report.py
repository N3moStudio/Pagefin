"""Build an offline report with ten examples from the Xcode test fixtures."""
from pathlib import Path
import base64
import csv
import json
import sys

examples = Path(__file__).resolve().parents[2] / "PagefinTests/Replay"
truth = json.loads((examples/"SmartDoc.json").read_text())
def read(path):
    frames = []
    counts = [[0,0] for _ in range(5)]
    triggers = []
    with open(path) as file:
        for row in csv.DictReader(file):
            bg, doc, frame = row["frame"].split("/")
            group = int(bg[-2:])-1
            counts[group][0] += 1
            counts[group][1] += int(float(row["iou"]) >= 0.90)
            if int(row["shutter"]):
                triggers.append(float(row["iou"]))
            key = bg+"-"+str(int(frame[6:10]))
            if doc != "datasheet001" or key not in truth:
                continue
            pairs = row["corner_pairs"]
            coords = list(map(float,pairs.split())) if pairs != "-" else []
            frames.append(dict(key=key,group=group, frame=int(frame[6:10]), truth=truth[key],
                               corners=list(zip(coords[::2],coords[1::2])), score=float(row["iou"])))
    assert len(frames)==10 and sum(n for n,_ in counts)==24889
    good = sum(t >= .90 for t in triggers)
    return {"counts":counts,"samples":frames, "good":good, "poor":len(triggers)-good, "miss":150-len(triggers),
            "total":sum(ok for _,ok in counts)}

info = {"opencv":read(sys.argv[1]), "swift":read(sys.argv[2]),
        "images":{name:base64.b64encode((examples/(name+".jpeg")).read_bytes()).decode("ascii") for name in truth}}
html = """<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Pagefin · Scanner replay</title>
<style>
*{box-sizing:border-box}body{background:#f4f4f1;color:#152129;font:16px/1.48 -apple-system,BlinkMacSystemFont,Arial,sans-serif;margin:0}main{margin:0 auto;max-width:1040px;padding:35px 23px 48px}
header{display:flex;gap:12px;align-items:center;padding-bottom:24px;border-bottom:1px solid #c9cecb;font-weight:bold}
header span{margin-left:auto;color:#536064;font-size:14px}h1{font-size:clamp(33px,5vw,54px);letter-spacing:-.05em;line-height:1.02;margin:36px 0 14px}
h2{font-size:23px;letter-spacing:-.025em;margin:0 0 12px}p{max-width:720px;margin:10px 0 18px}strong{color:#125950}
section{background:white;border:1px solid #e5e5e2;padding:22px;border-radius:25px;margin-top:20px}
.grid{display:grid;grid-template-columns:1.55fr 1fr;gap:25px}.subtle,small,footer{color:#536064;font-size:14px}
figure{position:relative;width:100%;padding-top:56.25%;margin:10px 0 0;border-radius:14px;overflow:hidden;background:#1a1a1a}
svg,img{position:absolute;inset:0;height:100%;width:100%}
.controls{display:flex;align-items:center;justify-content:space-between;gap:5px;flex-wrap:wrap;margin-top:12px}
button{font:inherit;font-size:14px;font-weight:600;cursor:pointer;border:none;color:#243537;padding:9px 13px;border-radius:15px;background:#eef0ec;min-height:40px}
button[aria-pressed=true]{background:#143d3a;color:white}
#bars button{display:grid;background:none;text-align:left;width:100%;padding:10px;border-radius:10px;gap:6px;margin-bottom:4px}
#bars span{display:flex;justify-content:space-between;gap:8px}#bars button[aria-pressed=true]{background:#edf4f2;color:#13433b}
#bars i{height:8px;border-radius:20px;background:#e7eae8}#bars b{height:100%;display:block;background:#28786f;border-radius:20px}
#score{font-weight:bold}p:last-child{margin-bottom:0}footer{margin-top:27px}a{color:#125950}label{font-size:14px;cursor:pointer}input{accent-color:#125950}
@media(max-width:730px){.grid{grid-template-columns:1fr;gap:22px}main{padding:22px 14px 35px}section{padding:16px}header{padding-bottom:14px}}
</style>
<main>
<header>Pagefin <span>Scanner research &nbsp; / &nbsp; Build 5</span></header>
<h1>Would the shutter fire<br>at the right time?</h1>
<p>We tried one capture rule with two detectors on the same 150 clips. Both struggled with clutter, so Pagefin keeps Apple’s camera. Use the buttons to compare the results.</p>
<button id="swift">Pagefin · Swift</button> <button id="opencv">OpenCV</button>
<p aria-live="polite"><strong id="good"></strong> good crops &nbsp; · &nbsp; <strong id="poor"></strong> poor crops &nbsp; · &nbsp; <strong id="miss"></strong> skipped</p>
<section class="grid">
<div>
<h2>Check the corners</h2>
<div class="subtle">The solid yellow outline is the prototype’s crop. The dashed white outline marks the labeled page.</div>
<figure><img id="scene" alt="Handheld photo of a printed datasheet"><svg viewBox="0 0 1920 1080" aria-hidden="true">
<polygon id="found" stroke="#ffcf23" stroke-width="12" fill="#ffcc0815"/>
<polygon id="target" stroke="white" stroke-width="8" stroke-dasharray="23 13" fill="none"/></svg></figure>
<div class="controls"><span id="score" aria-live="polite"></span><button id="frame">Next frame</button></div>
<div class="controls"><label><input type="checkbox" id="showFound" checked> Prototype</label><label><input type="checkbox" id="showTruth" checked> Labeled page</label></div>
</div>
<div><h2>Choose a scene</h2><div class="subtle">Share of frames with at least 90% overlap</div><div id="bars"></div>
<small>Each scene includes 30 documents. The preview shows two frames from the first document.</small></div>
</section>
<section><h2>What passed?</h2>
<p><strong><span id="total"></span> of 24,889 frames</strong> cleared the 90% threshold. A correct frame has high overlap between the proposed crop and the labeled region, measured as intersection over union.</p>
<p>For automatic capture, we required four consecutive outlines. Each corner had to stay within six pixels of its latest position in the 384 × 216 test image. We scored the first eligible frame per clip. The detector never saw the labels.</p>
<p>In a separate test OpenCV mistook all 40 synthetic dark screens for paper. The Swift detector rejected them. Swift is a helper for imported photos. OpenCV runs only in this experiment. This experiment measures a prototype on recorded footage. It cannot rank Apple or CamScanner, verify hardware focus, or measure live shutter lag.</p></section>
<footer>Data from <a href="https://github.com/jchazalon/smartdoc15-ch1-dataset">SmartDoc 2015 Challenge 1</a>, CC BY 4.0. Jean-Christophe Burie et al., “ICDAR2015 Competition on Smartphone Document Capture and OCR (SmartDoc)”, ICDAR 2015. Test images display normalized corner annotations. <a href="https://github.com/N3moStudio/Pagefin/tree/main/scripts/replay">Method and sources</a>.</footer>
</main>
<script>
const results=DATA, names=['Warm tabletop','Diagonal shadow','Bright side light','Pale surface','Cluttered desk'];
const el=id=>document.getElementById(id);
let group=0,frame=0,data;
function draw(){
const sample=data.samples.filter(x=>x.group===group)[frame];
el('scene').src='data:image/jpeg;base64,'+results.images[sample.key];
for(const [key,points] of [['found',sample.corners],['target',sample.truth]])el(key).setAttribute('points',points.map(([x,y])=>[1920*x,1080*y].join(',')).join(' '));
el('score').textContent='Frame '+sample.frame+' · '+(sample.corners.length?(100*sample.score).toFixed(1)+'% overlap':'No outline');
document.querySelectorAll('#bars button').forEach((button,index)=>button.setAttribute('aria-pressed',group===index));
}
function select(id){
data=results[id];
el('bars').replaceChildren();
for(const key of ['good','poor','miss','total'])el(key).textContent=data[key].toLocaleString('en-US');
for(const name of ['swift','opencv'])el(name).setAttribute('aria-pressed',name===id);
data.counts.forEach(([n,hits],index)=>{
let percent=100*hits/n;const b=document.createElement('button');
b.innerHTML='<span>'+names[index]+'<span>'+(percent>99.94 && percent<100?'&gt;99.9':percent.toFixed(1))+'%</span></span><i><b style="width:'+percent+'%"></b></i>';
b.onclick=()=>{group=index;frame=0;draw()};el('bars').appendChild(b)});
draw();
}
for(const id of ['swift','opencv'])el(id).onclick=()=>select(id);
el('frame').onclick=()=>{frame=1-frame;draw()};
el('showFound').oninput=e=>el('found').style.display=e.target.checked?'':'none';
el('showTruth').oninput=e=>el('target').style.display=e.target.checked?'':'none';
select('swift');
</script></html>"""
Path(sys.argv[3]).write_text(html.replace("DATA",json.dumps(info)))
