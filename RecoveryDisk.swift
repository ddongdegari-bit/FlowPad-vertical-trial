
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
            let bad=dir.appendingPathComponent("broken.flowpad")
            let archive=try Data(contentsOf:exported)
            try Data(archive.prefix(archive.count/2)).write(to:bad)
            do { _=try PortableNote.read(bad,root:other.root);return result }
            catch {result["truncatedRefused"]=true}

            let room=trialID(), lesson=trialID(), start=Date()
            let pending=BoardReviewRetry(saved:original,room:room,pages:[p.id])
            let blocker=StudyArchive.folder(store)
            guard !fm.fileExists(atPath:blocker.path) else {return result}
            try Data([1]).write(to:blocker,options:.withoutOverwriting)
            do {try pending.save(current:original,room:room,lesson:lesson,start:start,store:store);return result}
            catch {try fm.removeItem(at:blocker)}
            var changed=original
            var homework=stroke("homework")
            homework.z=3
            changed.pages[p.id]?.strokes.append(homework)
            changed.pages[p.id]?.t=24
            for pair in [(changed,room),(original,trialID())] {
                do {try pending.save(current:pair.0,room:pair.1,lesson:lesson,start:start,store:store);return result}
                catch LedgerError.conflict {}
            }
            guard StudyArchive.records(store).isEmpty else {return result}
            for _ in 0..<2 {
                try pending.save(current:store.load(bookID),room:room,lesson:lesson,start:start,store:store)
            }
            let rows=StudyArchive.records(store)
            guard rows.count==1,let row=rows.first else {return result}
            result["reviewRetry"]=StudyArchive.snapshot(row,store:store)?.pages[p.id]?.strokes==p.strokes

            // Exercise the production file paths on isolated local directories only.
            let base=dir.appendingPathComponent("local-test")
            try fm.createDirectory(at:base,withIntermediateDirectories:true)
            let (sync,assets)=try DriveFiles.folders(base,.sync)
            _=try DriveFiles.exchange(id:bookID,local:original,root:dir,dir:sync,assets:assets,files:[],kind:.sync,device:"one",verifyExisting:true)
            let received=try DriveFiles.exchange(id:bookID,local:nil,root:other.root,dir:sync,assets:assets,files:[bookID+".one.json"],kind:.sync,device:"two",verifyExisting:true)
            guard received==original else {return result}
            _=try DriveFiles.exchange(id:bookID,local:changed,root:other.root,dir:sync,assets:assets,files:[],kind:.sync,device:"two",verifyExisting:true)
            let updated=try DriveFiles.exchange(id:bookID,local:original,root:dir,dir:sync,assets:assets,files:[bookID+".two.json"],kind:.sync,device:"one",verifyExisting:true)
            let repeatPull=try DriveFiles.exchange(id:bookID,local:updated,root:dir,dir:sync,assets:assets,files:[bookID+".two.json"],kind:.sync,device:"one",verifyExisting:true)
            result["diskExchange"]=updated?.pages[p.id]?.strokes==changed.pages[p.id]?.strokes && repeatPull==nil
            let (back,backAssets)=try DriveFiles.folders(base,.backup)
            for _ in 0..<2 {
                _=try DriveFiles.exchange(id:bookID,local:changed,root:other.root,dir:back,assets:backAssets,files:[],kind:.backup,device:"two",verifyExisting:true)
            }
            let names=try fm.contentsOfDirectory(atPath:back.path).filter{$0.hasSuffix(".json")}
            guard names.count==1,let name=names.first else {return result}
            let copy=try DriveFiles.restore(name,from:base,root:dir)
            let finalBytes=try Data(contentsOf:sourceFile)
            guard let newPage=copy.order.first,newPage != p.id,copy.id != bookID else {return result}
            let oldSnapshot=StudyArchive.snapshot(row,store:store)
            result["diskRestore"]=copy.pages[newPage]?.strokes==changed.pages[p.id]?.strokes && finalBytes==before && oldSnapshot?.pages[p.id]?.strokes==p.strokes
        } catch {print("Synthetic restore failed",type(of:error))}
        return result
    }
}
#endif

#if targetEnvironment(simulator)
import Combine
extension SpeedTrial {
    @MainActor static func checkRemoteMenu() -> [String:Bool] {
        let room=RoomBrowser()
        var notifications=0
        let subscription=room.objectWillChange.sink { _ in notifications+=1 }
        defer { subscription.cancel() }
        var state=["audio":"true","status":"ready","desk":"1","lobby":"room",
                   "call":"0","play":"0","channel":"1"]
        room.applyRemoteStatus(state)
        let original=notifications
        for _ in 0..<120 { room.applyRemoteStatus(state) }
        let steady=original > 0 && notifications==original
        state["audio"]="false"
        room.applyRemoteStatus(state)
        let mic=notifications==original+1 && room.webMuted==false && room.channelOpen
        state["play"]="1"
        state["status"]="sound"
        room.applyRemoteStatus(state)
        let sound=room.needsPlayback && room.roomStatus=="sound" && notifications==original+3
        room.applyRemoteStatus(nil)
        let cleared=room.webMuted==nil && !room.channelOpen && !room.needsPlayback &&
            room.roomStatus.isEmpty && room.lobby.isEmpty && !room.nativeLobby
        let offline=notifications
        room.applyRemoteStatus(nil)
        let quiet=notifications==offline
        state["call"]="1"
        room.applyRemoteStatus(state)
        return ["menuSteady":steady,"menuMic":mic,"menuSound":sound,
                "menuReconnect":cleared && quiet && room.canCall && room.channelOpen && room.nativeLobby && room.lobby=="room"]
    }
}
#endif
