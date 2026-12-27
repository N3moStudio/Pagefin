"""Build an offline comparison with optional first captures from the RGB experiment."""
from pathlib import Path
import base64
import csv
import json
import argparse
import gzip

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("opencv", type=Path)
parser.add_argument("swift", type=Path)
parser.add_argument("output", type=Path)
parser.add_argument("--color", type=Path, help="RGB run without tracking")
parser.add_argument("--tracked", type=Path, help="Follow-up RGB run with tracking")
parser.add_argument("--dataset", type=Path, help="Include the original JPEGs at the color detector's first shutter")
args = parser.parse_args()
if (args.dataset or args.tracked) and not args.color:
    parser.error("--dataset and --tracked require --color")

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

info = {"opencv":read(args.opencv), "swift":read(args.swift),
        "images":{name:base64.b64encode((examples/(name+".jpeg")).read_bytes()).decode("ascii") for name in truth}}
for key, path in (("color", args.color), ("tracked", args.tracked)):
    if not path:
        continue
    info[key] = read(path)
    with path.open() as f:
        rows = list(csv.DictReader(f))
    captures = {r["frame"]: r for r in rows if int(r["shutter"])}
    eligible = [r for r in rows if int(r["eligible"])]
    info[key]["audit"] = dict(eligible=len(eligible), poor=sum(float(r["iou"]) < .90 for r in eligible))
    for split in ("dev", "holdout"):
        info[key]["audit"][split] = sum(r["split"] == split and float(r["iou"]) >= .90 for r in captures.values())
    if args.dataset and (key == "tracked" or not args.tracked):
        info["galleryFor"] = key
        gallery = []
        with gzip.open(args.dataset / "metadata.csv.gz", "rt") as f:
            for row in csv.DictReader(f):
                name = row["image_path"]
                if name not in captures:
                    continue
                path = (args.dataset / name).resolve()
                if not path.is_relative_to(args.dataset.resolve()):
                    raise ValueError("Unsafe dataset path")
                item = captures[name]
                xy = list(map(float, item["corner_pairs"].split()))
                gallery.append(dict(group=int(row["bg_name"][-2:])-1, doc=row["model_name"],
                                    frame=int(row["frame_index"]), split=item["split"],
                                    corners=list(zip(xy[::2], xy[1::2])),
                                    truth=[(float(row[p+"_x"])/1920, float(row[p+"_y"])/1080)
                                           for p in ("tl", "tr", "br", "bl")],
                                    score=float(item["iou"]), image=base64.b64encode(path.read_bytes()).decode("ascii")))
        assert len(gallery) == len(captures)
        info["gallery"] = sorted(gallery, key=lambda x: x["score"])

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
#options{justify-content:flex-start}
@media(max-width:580px){#options button{flex:1 0 45%}}
@media(max-width:730px){.grid{grid-template-columns:1fr;gap:22px}main{padding:22px 14px 35px}section{padding:16px}header{padding-bottom:14px}}
</style>
<main>
<header>Pagefin <span>Camera research &nbsp; / &nbsp; SmartDoc</span></header>
<h1>Would the shutter fire<br>at the right time?</h1>
<p>We tested one automatic shutter rule on 150 recorded clips. Each detector gets one attempt per clip. Pagefin still uses Apple’s camera on iPhone.</p>
<div id="options" class="controls"><button id="tracked" hidden>Tracking</button> <button id="color" hidden>Color only</button> <button id="swift">Swift</button> <button id="opencv">OpenCV</button></div>
<p aria-live="polite"><strong id="good"></strong> good crops &nbsp; · &nbsp; <strong id="poor"></strong> poor crops &nbsp; · &nbsp; <strong id="miss"></strong> skipped</p>
<p class="subtle" id="method"></p>
<section id="gallery" hidden>
<h2>Inspect the first captures</h2>
<div class="subtle">The capture with the lowest overlap appears first. Use the arrows to check each saved outline. A crop can pass even if something covers the text.</div>
<figure><img id="photo" alt="Recorded frame selected for capture"><svg viewBox="0 0 1920 1080" aria-hidden="true">
<polygon id="automatic" stroke="#ffcf23" stroke-width="8" fill="none"/>
<polygon id="labeled" stroke="white" stroke-width="6" stroke-dasharray="20 12" fill="none"/></svg></figure>
<div class="controls"><button id="previous" aria-label="Previous capture">←</button><strong id="index"></strong><button id="next" aria-label="Next capture">→</button></div>
<input style="width:100%" id="seek" aria-label="Capture number" type="range" min="1" value="1">
<div class="controls"><span id="detail" aria-live="polite"></span><label><input type="checkbox" id="showAuto" checked> Yellow crop</label><label><input type="checkbox" id="showLabel" checked> White label</label></div>
</section>
<section class="grid">
<div>
<h2>Compare sample frames</h2>
<div class="subtle">The solid yellow outline is the prototype’s crop. The dashed white outline marks the labeled page.</div>
<figure><img id="scene" alt="Handheld photo of a printed datasheet"><svg viewBox="0 0 1920 1080" aria-hidden="true">
<polygon id="found" stroke="#ffcf23" stroke-width="12" fill="#ffcc0815"/>
<polygon id="target" stroke="white" stroke-width="8" stroke-dasharray="23 13" fill="none"/></svg></figure>
<div class="controls"><span id="score" aria-live="polite"></span><button id="frame">Next frame</button></div>
<div class="controls"><label><input type="checkbox" id="showFound" checked> Prototype</label><label><input type="checkbox" id="showTruth" checked> Labeled page</label></div>
</div>
<div><h2>Choose a scene</h2><div class="subtle">Share of frames with at least 90% overlap</div><div id="bars"></div>
<small>Each scene includes 30 documents. These two sample frames come from the first document in each scene. The shutter may have fired at a different moment.</small></div>
</section>
<section><h2>What passed?</h2>
<p><strong><span id="total"></span> of 24,889 frames</strong> cleared the 90% threshold. A correct frame has high overlap between the proposed crop and the labeled region, measured as intersection over union.</p>
<p>For automatic capture, we required four consecutive outlines. Each corner had to stay within six pixels of its latest position on a 384 × 216 coordinate grid. We scored the first eligible frame per clip. The detector never saw the labels.</p>
<p id="audit" hidden></p>
<p>In a separate test OpenCV mistook all 40 synthetic dark screens for paper. The Swift detector rejected them. Swift is a helper for imported photos. OpenCV runs only in this experiment. This experiment measures a prototype on recorded footage. It cannot rank Apple or CamScanner, verify hardware focus, or measure live shutter lag.</p></section>
<footer>Data from <a href="https://github.com/jchazalon/smartdoc15-ch1-dataset">SmartDoc 2015 Challenge 1</a>, <a href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</a>. Jean-Christophe Burie et al., “ICDAR2015 Competition on Smartphone Document Capture and OCR (SmartDoc)”, ICDAR 2015. Test images display normalized corner annotations. <a href="https://github.com/N3moStudio/Pagefin/tree/main/scripts/replay">Method and sources</a>.</footer>
</main>
<script>
const results=DATA, names=['Warm tabletop','Diagonal shadow','Bright side light','Pale surface','Cluttered desk'];
const el=id=>document.getElementById(id);
const ids=['tracked','color','swift','opencv'].filter(id=>results[id]);
for(const id of ids)el(id).hidden=false;
function polygon(id,points){
el(id).setAttribute('points',points.map(([x,y])=>[1920*x,1080*y].join(',')).join(' '));
}
if(results.gallery?.length){
const total=results.gallery.length;
const show=i=>{
i=(i+total)%total;
const entry=results.gallery[i];
el('seek').value=i+1;
el('photo').src='data:image/jpeg;base64,'+entry.image;
polygon('automatic',entry.corners);polygon('labeled',entry.truth);
el('index').textContent=(i+1)+' / '+total+'  ·  '+(100*entry.score).toFixed(1)+'% overlap';
el('detail').textContent=names[entry.group]+' · '+entry.doc+' · Frame '+entry.frame+' · '+(entry.split==='dev'?'Development':results.tracked?'Originally held out':'Held out');
};
el('seek').max=total;
el('seek').oninput=e=>show(Number(e.target.value)-1);
el('previous').onclick=()=>show(Number(el('seek').value)-2);
el('next').onclick=()=>show(Number(el('seek').value));
el('showAuto').oninput=e=>el('automatic').style.display=e.target.checked?'':'none';
el('showLabel').oninput=e=>el('labeled').style.display=e.target.checked?'':'none';
show(0);
}
let group=0,frame=0,data;
function draw(){
const sample=data.samples.filter(x=>x.group===group)[frame];
el('scene').src='data:image/jpeg;base64,'+results.images[sample.key];
for(const [key,points] of [['found',sample.corners],['target',sample.truth]])polygon(key,points);
el('score').textContent='Frame '+sample.frame+' · '+(sample.corners.length?(100*sample.score).toFixed(1)+'% overlap':'No outline');
document.querySelectorAll('#bars button').forEach((button,index)=>button.setAttribute('aria-pressed',group===index));
}
function select(id){
data=results[id];
el('gallery').hidden=id!==results.galleryFor||!results.gallery?.length;
const a=data.audit;
el('audit').hidden=!a;
if(a){
const split=id==='tracked'?'Tracking was tuned after inspecting the skipped clip. All 150 clips now count as development data.':'The first run passed on '+a.dev+'/120 development clips and '+a.holdout+'/30 reserved clips. Six document designs were held out across the same five scenes.';
el('audit').textContent=split+' Across all '+a.eligible.toLocaleString('en-US')+' steady frames, '+a.poor+' fell below 90%. Adjacent frames are correlated. The detector also ignored all 200 synthetic backgrounds.';
}
const methods={
tracked:'We tuned corner tracking after seeing the one missed clip. This repeat run uses the same 150 clips at 768 × 432 in color. A passing crop overlaps the labeled page by at least 90%.',
color:'The original experiment used 768 × 432 color frames. We froze its rules before testing six reserved documents on five backgrounds.',
swift:'The Pagefin import helper uses 384 × 216 grayscale frames. The app also has additional checks and Apple Vision fallbacks.',
opencv:'The OpenCV contour baseline uses 384 × 216 grayscale frames. It runs outside the iPhone app.'
};
el('method').textContent=methods[id];
el('bars').replaceChildren();
for(const key of ['good','poor','miss','total'])el(key).textContent=data[key].toLocaleString('en-US');
for(const name of ids)el(name).setAttribute('aria-pressed',name===id);
data.counts.forEach(([n,hits],index)=>{
let percent=100*hits/n;const b=document.createElement('button');
b.innerHTML='<span>'+names[index]+'<span>'+(percent>99.94 && percent<100?'&gt;99.9':percent.toFixed(1))+'%</span></span><i><b style="width:'+percent+'%"></b></i>';
b.onclick=()=>{group=index;frame=0;draw()};el('bars').appendChild(b)});
draw();
}
for(const id of ids)el(id).onclick=()=>select(id);
el('frame').onclick=()=>{frame=1-frame;draw()};
el('showFound').oninput=e=>el('found').style.display=e.target.checked?'':'none';
el('showTruth').oninput=e=>el('target').style.display=e.target.checked?'':'none';
select(ids[0]);
</script></html>"""
args.output.write_text(html.replace("DATA", json.dumps(info).replace("<", r"\u003c")))
