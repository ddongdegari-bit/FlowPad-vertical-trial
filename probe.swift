#if targetEnvironment(simulator)
@MainActor private final class IsolatedSheetTrial {
    weak var old: PageCanvasController?
    weak var prevModel: AppModel?
    var canvas: PageCanvasController?
    var active: AppModel?
    var samples=[[String:Any]]()
    var high=0.0
    var monitor: Task<Void,Never>?
    func sample(_ mode:String,_ phase:String,_ count:Int,_ show:Double=0) {
        let value=FrameProbe.footprint()
        samples.append(["mode":mode,"phase":phase,"lines":count,"MiB":value,
                        "peak":max(value,high),"old":old != nil,"oldModel":prevModel != nil,"showMs":show])
        high=value
    }
    func make(_ num:Int)->[Stroke] {
        var lines=[Stroke]()
        for i in 0..<num {
            var points=[[Double]]()
            for j in 0..<27 {
                let x=Double(85+(i%6)*96+j*3)
                let y=Double(110+(i/6)*43+(j%7)*2)
                points.append([x,y,0.5])
            }
            var s=Stroke(id:"ink-"+String(i),z:Double(i+1),tool:"pen",color:"#192b33",width:3,pts:points)
            s.lessonAuthor=i%4==0 ? "student":"teacher"
            lines.append(s)
        }
        return lines
    }
    func paper(_ index:Int,_ lines:[Stroke])->Data {
        let bounds=CGRect(x:0,y:0,width:1000,height:1333.33)
        let format=UIGraphicsImageRendererFormat()
        format.opaque=true
        format.scale=2
        format.preferredRange = .standard
        let image=UIGraphicsImageRenderer(bounds:bounds,format:format).image { out in
            UIColor.white.setFill()
            out.fill(bounds)
            UIColor.gray.setStroke()
            out.stroke(bounds.insetBy(dx:40+CGFloat(index),dy:30))
            for s in lines { PageRenderer.drawStroke(s,in:out.cgContext,clip:bounds) }
        }
        return UIGraphicsPDFRenderer(bounds:bounds).pdfData { out in
            out.beginPage()
            image.draw(in:bounds)
        }
    }
    func book(_ app:AppModel,_ first:Int,_ flat:[Stroke])->Notebook {
        var pages=[String:Page]()
        var ids=[String]()
        for n in first..<(first+8) {
            let sha=autoreleasepool {app.store.putAsset(paper(n,n==8 ? flat:[]))}
            let id="page-"+String(n)
            pages[id]=Page(id:id,t:1,sec:"s",h:1333.33,paper:"blank",bg:Background(pdf:sha,n:1),pt:[1000,1333.33])
            ids.append(id)
        }
        let section=OpenPadCore.Section(id:"s",title:"fixture",pages:ids)
        return Notebook(id:newID(),title:"fixture",size:"a4",metaT:1,created:1,layout:Layout(t:1,sections:[section]),pages:pages)
    }
    func run(_ model:AppModel,mode:String) async {
        guard let scene=UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).first else {return}
        let window=UIWindow(windowScene:scene)
        let root=UIViewController()
        window.rootViewController=root
        window.isHidden=false
        window.windowLevel = .normal+1
        await FlowTrial.pause(250)
        monitor=Task { [weak self] in
            while !Task.isCancelled {
                let val=FrameProbe.footprint()
                if let self { self.high=max(self.high,val) }
                try? await Task.sleep(nanoseconds:50_000_000)
            }
        }
        sample(mode,"start",0)
        for (round,n) in [8,9,8].enumerated() {
            let total=n==9 ? 0:(round==0 ? 29:66)
            let lines=make(total)
            let flat=mode.hasPrefix("flat")
            let app=AppModel(classStore:model.store)
            app.continuous=false
            var nb=book(app,n==9 ? 9:1,flat ? lines:[])
            let id="page-"+String(n)
            nb.pages[id]?.strokes=flat || mode.hasPrefix("empty") ? [] : Array(lines.prefix(mode.hasPrefix("one") ? 1 : total))
            app.notebook=nb
            app.pageID=id
            let label=String(round)
            sample(mode,"pdf"+label,total)
            old=canvas
            prevModel=active
            canvas?.willMove(toParent:nil)
            canvas?.view.removeFromSuperview()
            canvas?.removeFromParent()
            canvas=nil
            active=nil
            let start=CACurrentMediaTime()
            let c=PageCanvasController(model:app)
            app.canvas=c
            root.addChild(c)
            c.view.frame=root.view.bounds
            root.view.addSubview(c.view)
            c.didMove(toParent:root)
            c.view.layoutIfNeeded()
            c.show(pageID:id,refit:true,from:app)
            active=app
            canvas=c
            let ms=(CACurrentMediaTime()-start)*1000
            sample(mode,"show"+label,total,ms)
            await FlowTrial.pause(850)
            sample(mode,"first"+label,total)
            await FlowTrial.pause(round==2 ? 7150:1700)
            sample(mode,"settled"+label,total)
            if round==2 {
                var values=[FrameProbe.footprint()]
                for _ in 0..<12 {
                    await FlowTrial.pause(400)
                    values.append(FrameProbe.footprint())
                }
                samples[samples.count-1]["hold"]=values
            }
            if round==2 {
                var draws=[Double]()
                for k in 0..<16 {
                    let t=CACurrentMediaTime()

                    if k%2==0 {
                        var extra=lines[0]
                        extra.id="extra"
                        app.notebook?.pages[id]?.strokes.append(extra)
                    } else {app.notebook?.pages[id]?.strokes.removeLast()}
                    c.reloadFromModel(neighbors:false)
                    draws.append((CACurrentMediaTime()-t)*1000)

                    await FlowTrial.pause(45)
                }
                sample(mode,"edit",total,draws.sorted()[8])
                c.simZoom(true)
                await FlowTrial.pause(700)
                c.simZoom(false)
                await FlowTrial.pause(1000)
                sample(mode,"zoom",total)
                let movement=await c.movementTrial()
                sample(mode,"movement",total,movement[1])
                samples[samples.count-1]["layoutMs"]=movement
                await c.extraTrial(app,id) { self.samples[self.samples.count-1]["marks"]=$0 }
                sample(mode,"outside",total)

            }
        }
        old=canvas
        prevModel=active
        canvas?.willMove(toParent:nil)
        canvas?.view.removeFromSuperview()
        canvas?.removeFromParent()
        canvas=nil
        active=nil
        window.isHidden=true
        window.rootViewController=nil
        await FlowTrial.pause(1400)
        sample(mode,"end",0)
        SheetCache.shared.clear()
        PDFAssets.shared.trim()
        await FlowTrial.pause(1300)
        sample(mode,"trim",0)
        monitor?.cancel()
        let data=try? JSONSerialization.data(withJSONObject:samples)
        try? data?.write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("trial-"+mode+".json"),options:.atomic)
    }
}

extension PageCanvasController {
    fileprivate func simZoom(_ up:Bool) {
        if up {scroll.zoomScale=min(scroll.maximumZoomScale,scroll.zoomScale*1.5)}
        else {fit()}
    }
    fileprivate func extraTrial(_ app:AppModel,_ id:String,_ report:([String:Any])->Void) async {
        guard let canvasWindow=view.window else {return}
        let initial=ink.bounds
        let source=app.notebook!.pages[id]!.strokes
        let full=pageView.bounds
        func marks(_ x:Double,_ y:Double)->[Stroke] {
            var pen=Stroke(id:"testPen",z:301,tool:"pen",color:"#000000",width:18,pts:[[x,y,1],[x+74,y,1]])
            pen.dashed=true
            let point=Stroke(id:"testDot",z:302,tool:"pen",color:"#000000",width:32,pts:[[x,y+44,1]])
            let hl=Stroke(id:"testMarker",z:303,tool:"hl",color:"#1111aa",width:22,pts:[[x,y+90,1],[x+80,y+90,1]])
            let round=Stroke(id:"testEdge",z:304,tool:"pen",color:"#000000",width:64,pts:[[x,y+170,1],[x+60,y+170,1]])
            return [pen,point,hl,round]
        }
        var measures=[Double]()
        var hit=[Int]()
        var widths=[Int]()
        func set(_ strokes:[Stroke]) {
            let start=CACurrentMediaTime()
            app.notebook?.pages[id]?.strokes=strokes
            reloadFromModel(neighbors:false)
            measures.append((CACurrentMediaTime()-start)*1000)
            widths.append(Int(ink.bounds.width))
            for s in strokes {
                let box=InkTiledView.box(s).intersection(full)
                precondition(ink.bounds.contains(box))
                let p=CGPoint(x:box.midX,y:box.midY)
                let q=ink.convert(p,to:pageView)
                precondition(hypot(q.x-p.x,q.y-p.y)<0.05)
            }
        }
        func scan(_ x:Double,_ y:Double)->[Int] {
            let format=UIGraphicsImageRendererFormat()
            format.scale=1
            format.opaque=true
            format.preferredRange = .standard
            let image=UIGraphicsImageRenderer(bounds:canvasWindow.bounds,format:format).image { _ in
                canvasWindow.drawHierarchy(in:canvasWindow.bounds,afterScreenUpdates:true)
            }
            guard let cg=image.cgImage,let data=cg.dataProvider?.data,let p=CFDataGetBytePtr(data),cg.bitsPerPixel==32 else {return [-1]}
            var result=[Int]()
            for pos in [(x+2,y),(x,y+44),(x+32,y+90),(x+30,y+170),(x-14,y+170)] {
                let loc=pageView.convert(CGPoint(x:pos.0,y:pos.1),to:canvasWindow)
                let px=Int(loc.x),py=Int(loc.y)
                guard px>=0,py>=0,px<cg.width,py<cg.height else {result.append(-1);continue}
                let i=py*cg.bytesPerRow+px*4
                result.append(Int(min(p[i],p[i+1],p[i+2],p[i+3])))
            }
            return result
        }
        let inside=source+marks(202,240), outside=source+marks(895,1120)
        set(inside)
        await FlowTrial.pause(650)
        hit+=scan(202,240)
        set(outside)
        await FlowTrial.pause(800)
        hit+=scan(895,1120)
        set(source)
        await FlowTrial.pause(600)
        hit+=scan(895,1120)
        set(outside)
        await FlowTrial.pause(650)
        hit+=scan(895,1120)
        set(source+marks(21,16))
        await FlowTrial.pause(750)
        hit+=scan(21,16)
        set(source)
        precondition(ink.bounds==full)
        report(["px":hit,"resizeMs":measures,"initialWidth":Int(initial.width),"widths":widths])
    }
    fileprivate func movementTrial() async ->[Double] {
        var times=[Double]()
        for j in 0..<144 {
            let k=j%36
            let start=CACurrentMediaTime()
            let delta=k<18 ? k : 35-k
            scroll.zoomScale=fitScale*(1+CGFloat(delta)*0.025)
            scroll.contentOffset=CGPoint(x:0,y:CGFloat(delta)*3)
            times.append((CACurrentMediaTime()-start)*1000)
            await FlowTrial.pause(24)
        }
        fit()
        await FlowTrial.pause(620)
        let sorted=times.sorted()
        return [sorted[72],sorted[136],sorted[143]]
    }
}
#endif
