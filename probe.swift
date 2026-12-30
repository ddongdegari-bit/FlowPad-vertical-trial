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
    private func admissions(_ book:Notebook,_ id:String) throws {
        let scope=try StudentSheet(book,pageID:id)
        let f=StudentPreview(scope:scope,image:UIImage(),pdf:Data([1,2,3]),digest:"test")
        for scoped in [false,true] {
            var upload=BookUpload(fixture:[FrozenSheet(f)])
            var access:SheetLink?=SheetLink(testPin:String(repeating:"a",count:64))
            weak var first=access
            weak var before=upload
            let accepted=AcceptedSheet(receipt:StudentReceipt(room:"test",page:scope.tag,sha256:"test",version:2),pdf:f.pdf,scope:scope,connection:scoped ? SheetLink(testPin:String(repeating:"a",count:64)) : access,ledger:nil)
            precondition(first != nil && before != nil)
            upload=BookUpload()
            access=nil
            precondition(before==nil && (first==nil)==scoped)
            precondition(accepted.connection?.session.delegate != nil && accepted.pdf==f.pdf)
            withExtendedLifetime((accepted,upload)) {}
        }
    }

    private func replacement(_ app:AppModel,_ page:Page) async {
        let surface=SheetSurface(frame:CGRect(x:0,y:0,width:1000,height:1333))
        surface.bind(page,model:app,scale:2)
        let old=surface.paper
        guard let snapshot=old.content else {preconditionFailure()}
        surface.deferTiles()
        await FlowTrial.pause(180)
        precondition(!old.isHidden)
        let image=UIGraphicsImageRenderer(size:CGSize(width:30,height:40)).image { $0.fill(CGRect(x:0,y:0,width:30,height:40)) }
        surface.installBackdrop(image)
        precondition(old.superview==nil && surface.paper !== old && old.content==nil)
        precondition(surface.paper.content==snapshot)
        surface.updateBackdrop(scale:image.scale+1)
        precondition(!surface.paper.isHidden && surface.paper.content==snapshot)
        surface.updateBackdrop(scale:image.scale)
        precondition(surface.paper.isHidden && surface.paper.content==snapshot)
        surface.installBackdrop(nil)
        precondition(surface.paper.content==snapshot && !surface.hasInstalledImage)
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
            if mode.hasPrefix("bounded") { c.limitFixture(lines) }
            active=app
            canvas=c
            let ms=(CACurrentMediaTime()-start)*1000
            sample(mode,"show"+label,total,ms)
            await FlowTrial.pause(850)
            sample(mode,"first"+label,total)
            await FlowTrial.pause(round==2 ? 7150:1700)
            sample(mode,"settled"+label,total)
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
        let testbook=book(model,1,[])
        try! admissions(testbook,"page-8")
        await replacement(model,testbook.pages["page-8"]!)
        precondition(old==nil && prevModel==nil)
        let data=try? JSONSerialization.data(withJSONObject:samples)
        try? data?.write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("trial-"+mode+".json"),options:.atomic)
    }
}

extension PageCanvasController {
    fileprivate func simZoom(_ up:Bool) {
        if up {scroll.zoomScale=min(scroll.maximumZoomScale,scroll.zoomScale*1.5)}
        else {fit()}
    }
    fileprivate func limitFixture(_ lines:[Stroke]) {
        guard !lines.isEmpty else {return}
        let box=lines.reduce(CGRect.null) { $0.union(InkTiledView.box($1)) }.insetBy(dx:-12,dy:-12).integral.intersection(pageView.bounds)
        ink.bounds=box
        ink.center=CGPoint(x:box.midX,y:box.midY)
        ink.setNeedsDisplay()
    }
}
#endif
