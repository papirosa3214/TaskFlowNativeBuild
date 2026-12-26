#!/usr/bin/env python3
"""Run the production context gauge projection on macOS, without SwiftUI or Simulator."""
from pathlib import Path
import subprocess, tempfile
root=Path(__file__).resolve().parents[1]
source=(root/'Sources/Chat/Composer/ChatComposerRoleControls.swift').read_text()
marker='enum ChatContextGaugeGeometry {'
if marker not in source:
    raise SystemExit('RED: context gauge geometry is not implemented')
start=source.index(marker);opening=source.index('{',start);end=opening+1;depth=1
while depth:
    depth+=(source[end]=='{')-(source[end]=='}');end+=1
production=source[start:end]
harness=r'''
var failures=0
func check(_ name:String,_ ok:Bool){print("\(ok ? "PASS":"FAIL") \(name)");if !ok{failures+=1}}
for value:Double? in [nil, .nan, .infinity, -.infinity] {
    check("unknown measurement has no needle",ChatContextGaugeGeometry.needleAngle(fraction:value)==nil)
}
for (fraction,angle) in [(-2.0,135.0),(0,135),(0.5,270),(1,405),(4,405)] {
    check("actual fraction maps to bounded needle position \(fraction)", ChatContextGaugeGeometry.needleAngle(fraction:fraction)==angle)
}
for value:Double? in [nil, .nan, .infinity, -.infinity, -1, 0] {
    check("no colored arc without positive measurement", ChatContextGaugeGeometry.bands(fraction:value).isEmpty)
}
let fractions: [(Double, [ChatContextGaugeGeometry.Zone])] = [
    (0.25, [.green]), (1.0/3, [.green]), (0.4, [.green,.yellow]),
    (0.5,[.green,.yellow]), (0.6,[.green,.yellow,.high]),
    (2.0/3,[.green,.yellow,.high]), (0.8,[.green,.yellow,.high,.red]), (2,[.green,.yellow,.high,.red])
]
for (fraction,zones) in fractions {
    let bands=ChatContextGaugeGeometry.bands(fraction:fraction)
    check("ordered color bands \(fraction)",bands.map(\.zone)==zones)
    check("colored arc ends exactly at needle \(fraction)",bands.last?.end==ChatContextGaugeGeometry.needleAngle(fraction:fraction))
    check("adjacent arcs meet \(fraction)", zip(bands,bands.dropFirst()).allSatisfy{ $0.end == $1.start })
}
let all=ChatContextGaugeGeometry.bands(fraction:1)
check("thresholds conform to requested thirds/half",all.map(\.end)==[225,270,315,405])
if failures>0{fatalError("context gauge projection failed")}
'''
with tempfile.TemporaryDirectory(prefix='tf-context-gauge-') as tmp:
    tmp=Path(tmp);main=tmp/'main.swift';main.write_text('import Foundation\n'+production+'\n'+harness);exe=tmp/'test'
    subprocess.run(['swiftc','-j','1',str(main),'-o',str(exe)],check=True,timeout=30)
    subprocess.run([str(exe)],check=True,timeout=30)
