import XCTest
import Foundation
@testable import OpenPadCore

final class PaletteCost:XCTestCase {
    func testCost() throws {
        let points = (0..<120).map { [Double($0),Double($0 % 35),0.56] }
        let p = Page(id:"p",t:1,sec:"s",h:1333,paper:"blank",pt:[600,800])
        var strokes = [Stroke]()
        for n in 0..<1600 {
            var s = Stroke(id:trialID(),z:Double(n),tool:"pen",color:"#123456",width:2.7,pts:points)
            s.lessonAuthor = n%2==0 ? "student":"teacher"
            strokes.append(s)
        }
        print("INK_BYTES",MemoryLayout<Stroke>.stride,MemoryLayout<LessonLine>.stride)
        var checksum=0
        func measure(_ name:String,_ count:Int,_ f:() throws -> Int) rethrows {
            var values=[Double]()
            for i in 0..<(count+2) {
                let t=DispatchTime.now().uptimeNanoseconds
                checksum &+= try f()
                if i>1 {values.append(Double(DispatchTime.now().uptimeNanoseconds-t)/1e6)}
            }
            values.sort()
            print("INK_MS",name,values[count/2],values[Int(Double(count)*0.95)])
        }
        measure("bounds1600",40) {
            var sum=0
            for s in strokes {sum += Int(Ink.bounds(s).2)}
            return sum
        }
        measure("move64",60) {
            var sum=0
            for s in strokes.prefix(64) {
                let v=s.transformed(x:20,y:20,scale:1.01,angle:0.42)
                sum += Int(v.pts[34][0])
            }
            return sum
        }
        try measure("normalize64",50) {
            var sum=0
            for s in strokes.prefix(64) {
                let l=try LessonLine(s,on:p,id:s.id,editing:true,writer:"teacher")
                sum += l.points.count
            }
            return sum
        }
        let encoder=JSONEncoder(),decoder=JSONDecoder()
        func codec(_ label:String) throws {
            let sample=Array(strokes.prefix(120))
            let data=try encoder.encode(sample)
            print("INK_JSON",label,data.count)
            try measure("save"+label,16){try encoder.encode(sample).count}
            try measure("open"+label,16){try decoder.decode([Stroke].self,from:data).count}
        }
        try codec("ordinary")
        #if PALETTE_CANDIDATE
        XCTAssertEqual(MemoryLayout<Stroke>.stride,160)
        XCTAssertEqual(MemoryLayout<LessonLine>.stride,120)
        let before=Array(strokes.prefix(120))
        let rgb=try decoder.decode(BoardRGB.self,from:encoder.encode("#ffff00"))
        for i in strokes.indices where strokes[i].lessonAuthor=="teacher" {strokes[i].boardColor=rgb}
        try codec("mapped")
        let after=Array(strokes.prefix(120))
        let samples=[before,after]
        let bytes=try samples.map {try encoder.encode($0)}
        let pencil=try decoder.decode([Stroke].self,from:bytes[1])
        XCTAssertEqual(pencil,after)
        for i in 0..<80 {
            for slot in (i%2 == 0 ? [0,1]:[1,0]) {
                let begin=DispatchTime.now().uptimeNanoseconds
                let data=try encoder.encode(samples[slot])
                let split=DispatchTime.now().uptimeNanoseconds
                let read=try decoder.decode([Stroke].self,from:bytes[slot])
                let end=DispatchTime.now().uptimeNanoseconds
                checksum += data.count + read.count
                print("PAIR_MS",i,slot,Double(split-begin)/1e6,Double(end-split)/1e6)
            }
        }
        #endif
        XCTAssertGreaterThan(checksum,0)
    }
}
