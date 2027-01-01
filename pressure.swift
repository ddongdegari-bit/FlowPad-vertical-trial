// CI only. The build prepends the app's unmodified Ink functions.
import Foundation
let samples = (0..<24000).map { Double(($0 * 19 + 7) % 997) / 996 }
@inline(never) func makePoints(_ s:Double) -> ([[Double]],Double) {
    var data=[[Double]](),sum=0.0
    data.reserveCapacity(samples.count)
    var prev:Double?
    for (i,v) in samples.enumerated() {
        if i%120==0 {prev=nil}
        let p=Ink.round3(Ink.shapePressure(v,sensitivity:s,previous:prev))
        data.append([Ink.round2(Double(i%120)*2.15),Ink.round2(Double(i/120)*3.1),p])
        sum+=Ink.pressureWidth(2,p)
        prev=p
    }
    return (data,sum)
}
var times=[[Double](),[Double]()], check=[0.0,0.0], slots=[0,0]
for i in 0..<36 {
    for k in (i%2==0 ? [0,1] : [1,0]) {
        let start=DispatchTime.now().uptimeNanoseconds
        let (points,sum)=makePoints(Double(k)/2)
        let ms=Double(DispatchTime.now().uptimeNanoseconds-start)/1e6
        if i>=4 {times[k].append(ms)}
        check[k]+=sum
        slots[k]=points.reduce(0){$0+$1.capacity}
        precondition(points.count==samples.count && points.allSatisfy{$0.count==3})
    }
}
precondition(check[0] != check[1] && slots[0]==slots[1])
for k in 0...1 {
    let ms=times[k].sorted()
    print("PRESSURE \(50*k)% 24k x32 median_ms=\((ms[15]+ms[16])/2) p95_ms=\(ms[30]) inner_capacity_bytes=\(slots[k]*MemoryLayout<Double>.stride)")
}
