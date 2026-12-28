"""Synthetic pose coordinates, no media or network."""
from pathlib import Path
import subprocess, tempfile
engine = Path(__file__).resolve().parents[2]/"ios-sofu/Sofu/Engine/WornRegions.swift"
src = engine.read_text().split("    #if canImport(Vision)")[0].replace("nonisolated enum", "enum") + """
}
func pair(_ y: CGFloat) -> [CGPoint] { [CGPoint(x:0.35,y:y), CGPoint(x:0.65,y:y)] }
func boxes(_ shoulders:[CGPoint], _ feet:[CGPoint], _ face:CGFloat?) -> [CGRect] {
    WornRegions.boxes(shoulders:shoulders, hips:pair(0.5), knees:pair(0.3), ankles:feet, faceBottom:face)
}
let result = boxes(pair(0.8),pair(0.1),0.84)
precondition(result.count == 2 && result[0].minY > 0.16 && result[0].maxY == result[1].minY)
precondition(boxes(pair(0.8),[],nil).count == 1)
precondition(boxes([],pair(0.1),nil).isEmpty)
precondition(boxes(pair(0.8),pair(0.1),0.6).isEmpty)
precondition(boxes(pair(0.51),pair(0.1),nil).isEmpty)
precondition(boxes(pair(0.8),pair(0.4),nil).count == 1)
print("6 pose region checks passed")
"""
with tempfile.TemporaryDirectory() as d:
    f=Path(d)/"regions.swift"
    f.write_text(src)
    subprocess.run(["swift","-module-cache-path",d+"/cache",str(f)],check=True)
