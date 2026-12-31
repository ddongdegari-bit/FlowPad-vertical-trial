
#if targetEnvironment(simulator)
extension SpeedTrial {
    @MainActor static func recoverCopiesFromDisk() -> [String:Bool] {
        var result=["recoveryDisk":false,"recoveryDraft":false,"recoverySealed":false,
                    "recoveryPortable":false,"recoveryIsolation":false]
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:dir) }
        do {
            let store=Store(root:dir)
            let pdf=UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:600,height:800)).pdfData { ctx in
                ctx.beginPage()
                ctx.cgContext.fill(CGRect(x:10,y:15,width:4,height:2))
            }
            let size=[600.0,800.0]
            guard PDFAssets.pageSizes(pdf)==[size] else {return result}
            let section=trialID(), bookID=trialID()
            func stroke(_ id:String)->Stroke {
                Stroke(id:id,z:1,tool:"pen",color:"#192b33",width:2,pts:[[120,210,0.3],[140,230,0.7]])
            }
            var marker=stroke("teacher")
            marker.tool="hl";marker.markerAlpha=0.4;marker.lessonAuthor="teacher";marker.z=2
            let p=Page(id:trialID(),t:10,sec:section,h:1333.33,paper:"blank",pt:size,strokes:[stroke("a"),marker])
            let layout=Layout(t:1,sections:[OpenPadCore.Section(id:section,title:"",pages:[p.id])])
            let original=Notebook(id:bookID,title:"Synthetic",size:"letter",metaT:1,created:1,layout:layout,pages:[p.id:p])
            guard store.save(original),store.load(bookID)==original else {return result}
            let sourceFile=dir.appendingPathComponent("notebooks/"+bookID+".json")
            let before=try Data(contentsOf:sourceFile)
            let win=try BoardWindow(book:original,at:1,document:trialID())
            let hash=sha256Hex(pdf)
            var copies=[Notebook]()
            for sealed in [false,true] {
                let s=try win.sheets(original)[0]
                let room=trialID()
                var log=try LessonLedger(s,tag:s.tag,digest:hash,bookMode:true,window:win)
                try log.seedEdits(room:room)
                guard let seed=log.seed else {return result}
                var state=LessonState(room:room,page:s.tag,sha256:hash,revision:1,strokes:seed.strokes,sealed:sealed)
                state.seeded=true
                try log.observe(state,room:room)
                let journal=try SheetJournal(s.tag)
                guard !fm.fileExists(atPath:journal.root.path) else {return result}
                defer { try? fm.removeItem(at:journal.root) }
                try journal.write(log,pdf:pdf)
                if !sealed {
                    var h=stroke("changed")
                    h.tool="hl";h.markerAlpha=0.4
                    let op=try log.prepare([h,stroke("left"),stroke("right")],removed:["teacher","a"],page:p,
                                           parents:["left":"a","right":"a","changed":"teacher"])
                    try journal.append(op)
                }
                let found=try BoardRecovery.list(in:SheetJournal.directory(),book:bookID,source:p.id)
                guard found.count==1,found.first?.id==s.tag,found.first?.sealed==sealed else {return result}
                let (read,backdrop)=try journal.recovery(book:bookID,source:p.id)
                guard backdrop==pdf,read.pending==log.pending else {return result}
                let recovered=try BoardRecovery.makeCopy(read,points:size,title:"Reopened")
                let note=recovered.notebook
                guard note.id != bookID,note.order.count==(sealed ? 1:2),
                    let first=note.pages[note.order[0]],first.strokes.count==2,first.bg?.pdf==hash,
                    store.putAsset(backdrop,expected:hash),store.save(note) else {return result}
                copies.append(note)
                if sealed {result["recoverySealed"] = !recovered.hasDraft}
                else if let draft=note.pages[note.order[1]] {
                    result["recoveryDraft"]=recovered.hasDraft && draft.strokes.compactMap(\.lessonAuthor)==["student","student","teacher"] && draft.strokes.last?.markerAlpha==0.4
                }
            }
            let reopened=Store(root:dir)
            result["recoveryDisk"]=copies.count==2 && reopened.index.count==3 && copies.allSatisfy{reopened.load($0.id)==$0} && reopened.assetData(hash)==pdf
            let after=try Data(contentsOf:sourceFile)
            result["recoveryIsolation"]=before==after && reopened.load(bookID)==original
            let exported=try PortableNote.export(copies[0].id,root:dir)
            let other=Store(root:dir.appendingPathComponent("second"))
            let imported=try PortableNote.read(exported,root:other.root)
            guard imported.id != copies[0].id,imported.order.count==2 else {return result}
            for (a,b) in zip(copies[0].order,imported.order) {
                guard a != b,var left=copies[0].pages[a],let right=imported.pages[b] else {return result}
                left.id=b
                guard left==right else {return result}
            }
            result["recoveryPortable"]=exported.pathExtension=="flowpad" && other.assetData(hash)==pdf
        } catch {print("Synthetic restore failed",type(of:error))}
        return result
    }
}
#endif
