#!/usr/bin/env python3
"""Run production idle-backdrop cache and animation eligibility on the host."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
source=(root/'Sources/Chat/Composer/GlyphMoundCanvas.swift').read_text()
def extract(marker):
    if marker not in source:raise SystemExit('RED: missing '+marker)
    start=source.index(marker);opening=source.index('{',start);end=opening+1;depth=1
    while depth:
        depth+=(source[end]=='{')-(source[end]=='}');end+=1
    return source[start:end]
production=extract('struct GlyphBackdropCache<')+'\n'+extract('enum GlyphBackdropPlayback {')
canvas_source=source[source.index('struct GlyphMoundCanvas: View {'):]
start=canvas_source.index('var body: some View {')
opening=canvas_source.index('{',start);end=opening+1;depth=1
while depth:
    depth+=(canvas_source[end]=='{')-(canvas_source[end]=='}');end+=1
body=canvas_source[opening+1:end-1]
production+='\n'+r'''
@resultBuilder enum BranchBuilder {
    static func buildBlock(_ value:Int)->Int{value}
    static func buildEither(first:Int)->Int{first}
    static func buildEither(second:Int)->Int{second}
}
final class CanvasBranchProbe {
    var frozenTime:Double?
    var microphoneReads=0
    var timelines=0
    var frozenRenders=0
    func frozenCanvas(at time:Double)->Int{frozenRenders+=1;return 1}
    var liveCanvas:Int{microphoneReads+=1;timelines+=1;return 2}
    @BranchBuilder var body:Int { __BODY__ }
}
'''.replace('__BODY__',body)

harness=r'''
var failures=0
func check(_ n:String,_ ok:Bool){print("\(ok ? "PASS":"FAIL") \(n)");if !ok{failures+=1}}
struct Key:Equatable {let width:Int;let dark:Bool;let scale:Int}
var cache=GlyphBackdropCache<Key,Double>()
var renderCalls=0
let key=Key(width:330,dark:true,scale:3)
func render(_ time:Double)->Double? {renderCalls+=1;return time}
cache.prepare(for:key,render:render)
check("initial backdrop renders two snapshots",renderCalls==2 && cache.frames.count==2)
for _ in 0..<100 {cache.prepare(for:key,render:render)}
check("typing/height updates with same raster key do not redraw glyphs",renderCalls==2)
cache.prepare(for:Key(width:400,dark:true,scale:3),render:render)
check("width change renders one new pair",renderCalls==4)
cache.prepare(for:Key(width:400,dark:false,scale:3),render:render)
check("theme change renders one new pair",renderCalls==6)
cache.prepare(for:Key(width:400,dark:false,scale:2),render:render)
check("display scale change renders one new pair",renderCalls==8)
check("two poses are different",cache.frames[0] != cache.frames[1])
check("visible foreground idle mode can breathe",GlyphBackdropPlayback.shouldAnimate(visible:true,active:true,reduceMotion:false,lowPower:false))
check("dictation hides and stops backdrop",!GlyphBackdropPlayback.shouldAnimate(visible:false,active:true,reduceMotion:false,lowPower:false))
check("background application stops backdrop",!GlyphBackdropPlayback.shouldAnimate(visible:true,active:false,reduceMotion:false,lowPower:false))
check("reduce motion stops backdrop",!GlyphBackdropPlayback.shouldAnimate(visible:true,active:true,reduceMotion:true,lowPower:false))
check("low power mode stops backdrop",!GlyphBackdropPlayback.shouldAnimate(visible:true,active:true,reduceMotion:false,lowPower:true))
let probe=CanvasBranchProbe()
probe.frozenTime=1.2
_ = probe.body
check("snapshot path never reads microphone",probe.microphoneReads==0)
check("snapshot path never constructs a TimelineView",probe.timelines==0 && probe.frozenRenders==1)
probe.frozenTime=nil
_ = probe.body
check("live dictation still selects existing renderer",probe.microphoneReads==1 && probe.timelines==1)
if failures>0{fatalError("idle backdrop work policy failed")}
'''
with tempfile.TemporaryDirectory(prefix='tf-glyph-backdrop-') as tmp:
    tmp=Path(tmp);main=tmp/'main.swift';main.write_text('import Foundation\n'+production+'\n'+harness);exe=tmp/'run'
    subprocess.run(['swiftc','-j','1',str(main),'-o',str(exe)],check=True,timeout=30)
    subprocess.run([str(exe)],check=True,timeout=30)
