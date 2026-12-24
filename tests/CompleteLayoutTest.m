classdef CompleteLayoutTest < matlab.unittest.TestCase
    % Public R2023b integration contract. All edits use owned diagrams.
    properties (Access=private)
        folder
        out
        args
    end
    properties (TestParameter)
        interruption={'initial','afterAuto','final'}
        edit={'manual','resave','replace'}
        scenario={'slrgex_vdp','slrgex_f14','slrgex_sf_car'}
    end
    methods (TestClassSetup)
        function addDemos(t)
            old=path; t.addTeardown(@()path(old)); addpath(demos(),'-end');
        end
    end
    methods (TestMethodSetup)
        function makeFolder(t)
            f=tempname; [ok,msg,id]=mkdir(f); assert(ok && isempty(id),'%s',msg);
            t.addTeardown(@()rmdir(f,'s')); t.folder=f; t.out=fullfile(f,'published');
            t.args={'Mode','complete','OpenPreview',false,'OutputDir',t.out};
        end
    end
    methods (Test)
        function noEligibleBlock(t)
            s=t.model(); empty=add_block('built-in/SubSystem',[s '/Empty']);
            add_block('built-in/Inport',[s '/Outside']); save_system(s,fullfile(t.folder,[s '.slx']));
            r=simunanju.previewLayout(s,t.args{:},'Selection',empty,'IncludeBlocksWithoutPorts',false, ...
                'Style',struct('InportColor','cyan'));
            t.verifyTrue(r.restricted && ~r.accepted && ~r.stability.verified && ~isfolder(t.out));
            t.verifyEmpty(r.eligibleBlocks); t.verifyEqual(r.excludedBlocks,"Empty");
            t.verifyTrue(contains(r.reason,'没有可处理的块') && isempty(r.file));
            t.verifyError(@()simunanju.previewLayout(s,t.args{:},'Strategies',"joint-terminals"),'simunanju:preview:Strategy');
            t.verifyError(@()simunanju.previewLayout(s,t.args{:},'OptimizeRefineHeights',2),'simunanju:preview:Heights');
        end
        function fanPrecheckKeepsStyle(t)
            [s,~]=t.styleFixture(); before=frame(s);
            r=simunanju.previewLayout(s,'OpenPreview',false,'OutputDir',t.out, ...
                'Strategies',"fan-trunks",'Style',struct('InportColor','cyan'));
            t.assertTrue(r.accepted && r.styleChanged && strcmp(r.strategy,'style-only'),r.reason);
            t.verifyTrue(isempty(r.trials(1).metrics) && contains(r.trials(1).reason,'没有分支'));
            goal=readWinner(r); t.verifyTrue(isequaln(before.geometry,goal.geometry) && isequaln(before,frame(s)));
        end
        function cancelBeforePublish(t,interruption)
            [s,file]=t.styleFixture(); [~,st]=t.history(s); st.push('redo',@()[],@()[]); st.undo();
            hash=Simulink.getFileChecksum(file); before=frame(s); stop=strcmp(interruption,'initial');
            r=simunanju.previewLayout(s,t.args{:},'Style',struct('InportColor','cyan'), ...
                'OnProgress',@progress,'IsCancelled',@()wasStopped());
            t.verifyTrue(r.cancelled && ~r.accepted && ~r.stability.verified && isempty(r.file));
            t.verifyTrue(isequaln(before,frame(s)) && strcmp(get_param(s,'Dirty'),'off'));
            t.verifyTrue(~isfolder(t.out) && strcmp(hash,Simulink.getFileChecksum(file)));
            t.verifyTrue(st.depth()==0 && st.peekRedoName()=="redo");
            t.verifyEqual(strcmp(r.stages(1).status,'accepted'),~strcmp(interruption,'initial'));
            function progress(~,~,label)
                stop=stop || (strcmp(interruption,'afterAuto') && startsWith(label,'端点联合优化：')) || ...
                    (strcmp(interruption,'final') && strcmp(label,'综合布局：复核原图'));
            end
            function tf=wasStopped()
                tf=stop;
            end
        end
        function staleSource(t,edit)
            [s,file]=t.styleFixture(); old=get_param(s,'Handle'); hash=Simulink.getFileChecksum(file);
            t.verifyError(@()simunanju.previewLayout(s,t.args{:},'Style',struct('InportColor','cyan'), ...
                'OnProgress',@change),'simunanju:preview:SourceChanged');
            t.verifyFalse(isfolder(t.out)); t.verifyTrue(bdIsLoaded(s));
            t.verifyEqual(strcmp(get_param(s,'Dirty'),'on'),strcmp(edit,'manual'));
            t.verifyEqual(~strcmp(Simulink.getFileChecksum(file),hash),strcmp(edit,'resave'));
            t.verifyEqual(isequal(get_param([s '/Input'],'Position'),[80 80 110 100]),strcmp(edit,'manual'));
            function change(~,~,label)
                if ~strcmp(label,'综合布局：复核原图'),return;end
                switch edit
                    case 'manual'
                        set_param([s '/Input'],'Position',[80 80 110 100]);
                    case 'resave'
                        set_param(s,'StopTime','45.125');save_system(s,'SaveDirtyReferencedModels','off');
                    case 'replace'
                        close_system(old,0); h=load_system(file); t.addTeardown(@()close_system(h,0));
                end
            end
        end
        function styleOnlyDirty(t)
            s=t.model(); p=add_block('built-in/Inport',[s '/Input'],'Position',[100 90 130 110]);
            [ctx,st]=t.history(s); before=frame(s);
            r=simunanju.previewCurrentDiagram(s,t.args{:},'Style',struct('InportColor','cyan'));
            t.assertTrue(r.accepted && r.styleChanged && r.styleOnly,r.reason);
            t.verifyTrue(isequaln(frame(s),before) && isempty(get_param(s,'FileName')));
            a=simunanju.applyLayoutInPlace(r,ctx); t.verifyTrue(a.undo && a.movedBlocks==0);
            t.verifyEqual(get_param(p,'BackgroundColor'),'cyan'); st.undo(); t.verifyTrue(isequaln(before,frame(s)));
        end
        function manualNoteAfterPreview(t)
            s=t.model(); addChain(s); [ctx,st]=t.history(s);
            note=Simulink.Annotation(s,'Keep my manual note'); note.Position=[110 350 320 375];
            r=simunanju.previewCurrentDiagram(s,t.args{:}); t.assertTrue(r.accepted,r.reason);
            note.Position=note.Position+[0 25 0 25]; manual=frame(s);
            t.verifyError(@()simunanju.applyLayoutInPlace(r,ctx),'simunanju:apply:SourceChanged');
            t.verifyTrue(isequaln(manual,frame(s)) && st.depth()==0 && isempty(get_param(s,'FileName')));
        end
        function dirtyAndDryRun(t)
            s=t.model(); addChain(s); [ctx,st]=t.history(s); before=frame(s);
            ctx.DryRun=true; action=simunanju.actions.CompleteLayout(); action.run(ctx); ctx.DryRun=false;
            t.verifyTrue(st.depth()==0 && isequaln(frame(s),before) && isempty(get_param(s,'FileName')));
            r=simunanju.previewCurrentDiagram(s,t.args{:}); t.assertTrue(r.accepted,r.reason);
            t.verifyTrue(strcmp(r.kind,'diagram-only') && numel(dir(fullfile(t.out,'**','*.slx')))==2);
            t.verifyTrue(isequaln(frame(s),before) && strcmp(get_param(s,'Dirty'),'on'));
            a=simunanju.applyLayoutInPlace(r,ctx); t.verifyTrue(a.undo); checkReplay(t,s,st,before);
            st.undo(); set_param([s '/A'],'Position',[30 50 70 80]); manual=frame(s);
            t.verifyError(@()simunanju.applyLayoutInPlace(r,ctx),'simunanju:apply:SourceChanged');
            t.verifyTrue(isequaln(frame(s),manual) && st.canRedo() && isempty(get_param(s,'FileName')));
        end
        function selectedSubsystem(t)
            [s,layer]=make_complex_fixture(t.folder,24); h=get_param(s,'Handle');t.addTeardown(@()close_system(h,0));
            part=["Drive";"Trim";"Error";"RateLaw";"State";"Next"]; names=[part+"_c01_s01";part+"_c02_s01"];
            handles=cell2mat(get_param(cellstr(string(layer)+"/"+names),'Handle'));
            [ctx,st]=t.history(layer); guard=simunanju.layout.selectionGuard(layer,names); before=frame(layer);
            t.assertTrue(~isempty(guard.independentSegments) && ~isempty(guard.fixedLimbs));
            r=simunanju.previewLayout(layer,t.args{:},'Selection',handles,'OptimizeBlockHeights',false,'OptimizeRefineHeights',true);
            t.assertTrue(r.accepted && r.restricted && ~r.optimizeBlockHeights && r.optimizeRefineHeights,r.reason);
            t.verifyEqual(sort(r.eligibleBlocks),sort(names));t.verifyEqual(r.stages(2).status,'skipped');
            t.verifyEqual(r.movedNotes,0);
            a=simunanju.applyLayoutInPlace(r,ctx); t.verifyTrue(a.undo);
            t.verifyTrue(isequaln(guard,simunanju.layout.selectionGuard(layer,names))); checkReplay(t,layer,st,before);
        end
        function standaloneDetour(t)
            % No overlap, but the standalone repair still has work to do.
            s=t.model(); add_block('built-in/Constant',[s '/A'],'Position',[60 60 100 90]);
            add_block('built-in/Gain',[s '/B'],'Position',[360 60 400 90]);
            l=add_line(s,'A/1','B/1'); p=get_param(l,'Points');
            set_param(l,'Points',[p(1,:);160 75;160 150;280 150;280 75;p(end,:)]);
            save_system(s,fullfile(t.folder,[s '.slx'])); before=frame(s);
            opts={'Mode','refine','OutputDir',t.out,'OpenPreview',false,'ForceReevaluate',true};
            a=simunanju.previewLayout(s,opts{:},'Strategies',"refine-overlaps");
            b=simunanju.previewLayout(s,opts{:},'Strategies',["refine-routing","refine-overlaps","fan-trunks"]);
            t.assertTrue(a.accepted && b.accepted && a.baseline.numBlockOverlaps==0 && a.baseline.numBends>0);
            t.verifyTrue(a.metrics.numBends==0 && b.metrics.numBends==0 && isempty(b.trials(2).metrics));
            t.verifyTrue(isequaln(readWinner(a),readWinner(b)) && isequaln(frame(s),before));
        end
        function emptyBackdrop(t)
            s=t.model(); addChain(s);
            blank=Simulink.Annotation(s,sprintf('  \n    \n   '));
            set_param(blank.Handle,'FixedHeight','on','FixedWidth','on','BackgroundColor','lightBlue');
            blank.Position=[90 35 280 110]; original=frame(s);
            t.verifyTrue(isempty(strtrim(get_param(blank.Handle,'PlainText'))));
            t.verifyEqual(simunanju.layout.clearNoteCollisions(s),0);
            t.verifyTrue(isequaln(original,frame(s)));
        end
        function obstructedNotes(t)
            % This R2023b sample has a bold title and a rich-text Dashboard link.
            s=t.demo('slrgex_fuelsys'); [ctx,st]=t.history(s); before=frame(s);
            r=simunanju.previewLayout(s,t.args{:},'ForceReevaluate',true);
            t.assertTrue(r.accepted && r.movedNotes>=2 && isempty(r.noteReason),r.noteReason);
            t.verifyTrue(isequaln(frame(s),before));
            goal=readWinner(r); a=simunanju.applyLayoutInPlace(r,ctx);
            t.assertTrue(a.undo && isequaln(frame(s),goal));
            notes=find_system(s,'SearchDepth',1,'FindAll','on','Type','annotation');
            heading=notes(strcmp(get_param(notes,'FontWeight'),'bold'));
            link=notes(contains(get_param(notes,'PlainText'),'Open the Dashboard'));
            t.assertTrue(isscalar(heading) && isscalar(link));
            titleRect=get_param(heading,'Position'); linkRect=get_param(link,'Position');
            [q,detail]=simunanju.metrics.layoutMetrics(s); seg=detail.segments;
            t.verifyTrue(titleRect(4)<min([goal.geometry.positions(:,2);seg(:,2);seg(:,4)]));
            t.verifyTrue(isClear(linkRect,goal.geometry.positions,seg));
            t.verifyTrue(q.numCrossings==r.stages(end).metrics.numCrossings && q.numBends==r.stages(end).metrics.numBends);
            checkReplay(t,s,st,before);
        end
        function stageResults(t,scenario)
            s=t.demo(scenario); file=get_param(s,'FileName'); hash=Simulink.getFileChecksum(file);
            [ctx,st]=t.history(s); before=frame(s); beforeMetrics=simunanju.metrics.layoutMetrics(s);
            r=simunanju.previewLayout(s,t.args{:},'ForceReevaluate',true);
            t.assertTrue(r.accepted && r.stability.verified && r.stability.allStagesVerified && ~r.routingOnly,r.reason);
            t.verifyEqual({r.stages.name},{'auto','joint-terminals','refine'});
            t.verifyEqual(r.strategy,'complete');
            t.verifyTrue(all(ismember({r.stages.status},{'accepted','retained','skipped'})));
            for k=1:numel(r.stages)
                t.verifyTrue(~isempty(r.stages(k).metrics),sprintf('Stage %d has no metrics.',k));
                if strcmp(r.stages(k).status,'accepted')
                    t.verifyTrue(~isempty(r.stages(k).strategy),sprintf('Accepted stage %d has no strategy.',k));
                end
                t.verifyTrue(~isempty(r.stages(k).reason),sprintf('Stage %d has no decision reason.',k));
            end
            [quality,why]=simunanju.metrics.qualityGate(beforeMetrics,r.metrics,r.strategy);
            t.assertTrue(quality,why);
            t.verifyTrue(isequaln(before,frame(s)) && st.depth()==0 && strcmp(get_param(s,'Dirty'),'off'));
            t.verifyTrue(numel(dir(fullfile(t.out,'**','*.slx')))==1 && ~bdIsLoaded(r.previewScope));
            goal=readWinner(r);
            a=simunanju.applyLayoutInPlace(r,ctx); t.verifyTrue(a.undo && isequaln(goal,frame(s)));
            checkReplay(t,s,st,before);t.verifyEqual(Simulink.getFileChecksum(file),hash);
        end
        function cancelDuringJoint(t)
            s=t.demo('slrgex_f14'); before=frame(s); stop=false;
            r=simunanju.previewLayout(s,t.args{:},'OnProgress',@cancel,'IsCancelled',@wasStopped);
            t.verifyTrue(r.cancelled && ~r.accepted && ~isfolder(t.out) && isequaln(frame(s),before));
            t.verifyGreaterThanOrEqual(numel(r.stages),2);
            t.verifyTrue(any(ismember({r.stages.status},{'cancelled','skipped'})), ...
                'Cancellation did not stop at the joint stage.');
            function cancel(~,~,label)
                stop=startsWith(label,'端点联合优化：');
            end
            function tf=wasStopped()
                tf=stop;
            end
        end
        function verifiedViewer(t)
            % The disk winner and the diagram after Open need not be identical.
            s=t.demo('slrgex_sf_car'); open_system(s,'window'); before=frame(s);
            [ctx,st]=t.history(s); file=get_param(s,'FileName'); hash=Simulink.getFileChecksum(file);
            r=simunanju.previewLayout(s,'Mode','complete','OpenPreview',true,'OutputDir',t.out);
            t.assertTrue(r.accepted,r.reason); t.addTeardown(@()closeViewer(r));
            checkViewer(t,r); t.verifyTrue(isequaln(before,frame(s)) && st.depth()==0);
            a=simunanju.applyLayoutInPlace(r,ctx); t.assertTrue(a.undo);
            after=frame(s); t.verifyTrue(isequaln(after.geometry,r.previewGeometry));
            checkReplay(t,s,st,before); t.verifyEqual(Simulink.getFileChecksum(file),hash);
        end
        function dispatchSavedChart(t)
            s=t.demo('slrgex_sf_car'); file=get_param(s,'FileName'); hash=Simulink.getFileChecksum(file);
            % R2023b can split the throttle branch on first open with Dirty off.
            open_system(s,'window'); [~,st]=t.history(s); before=frame(s);
            setting=get_param(0,'LineUpdate'); t.assertEqual(get_param(s,'Dirty'),'off');
            action=simunanju.actions.CompleteLayout(); info=struct('uiObject',get_param(s,'Object'));
            item=action.menuItem(info); t.assertEqual(item.state,'Enabled'); callback=item.callback; callback(info);
            checkReplay(t,s,st,before);t.verifyEqual(Simulink.getFileChecksum(file),hash);
            t.verifyEqual(get_param(0,'LineUpdate'),setting);
            t.verifyError(@()simunanju.previewCurrentDiagram(s,t.args{:}),'simunanju:preview:ChartCopy');
            t.verifyTrue(st.depth()==1 && ~isfolder(t.out));
        end
    end
    methods (Access=private)
        function s=model(t)
            [~,token]=fileparts(t.folder);s=['snj_complete_' token(end-11:end)];
            h=new_system(s,'Model','ErrorIfShadowed'); t.addTeardown(@()closeOwned(h));
        end
        function [s,file]=styleFixture(t)
            s=t.model();add_block('built-in/Inport',[s '/Input'],'Position',[100 90 130 110]);
            file=fullfile(t.folder,[s '.slx']);save_system(s,file);
        end
        function s=demo(t,name)
            [file,guard]=diagnosticCopy(fullfile(demos(),[name '.slx']),true);
            t.addTeardown(@()delete(guard)); h=load_system(file); t.addTeardown(@()close_system(h,0)); s=getfullname(h);
        end
        function [ctx,st]=history(t,s)
            ctx=simunanju.Context(s);st=ctx.undoStack(); reg=simunanju.undo.ActionStack.registry();
            t.addTeardown(@()remove(reg,s)); t.assertTrue(st.depth()==0);
        end
    end
end

function folder=demos()
folder=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
end
function closeOwned(h)
if ishandle(h),close_system(h,0);end
end
function addChain(s)
add_block('built-in/Constant',[s '/A'],'Position',[300 180 340 210]);
add_block('built-in/Gain',[s '/B'],'Position',[120 60 160 90]);
add_block('built-in/Terminator',[s '/C'],'Position',[440 140 460 160]);
a=add_line(s,'A/1','B/1','autorouting','on'); set_param(a,'Name','kept','Tag','before');
add_line(s,'B/1','C/1','autorouting','on');
end
function f=frame(s)
[f.semantic,f.geometry,f.tree]=simunanju.layout.diagramSignature(s); f.style=simunanju.layout.styleSnapshot(s);
canvas=simunanju.layout.selectionGuard(s,strings(0,1)); f.notes=canvas.annotations;
end
function checkViewer(t,r)
[~,name]=fileparts(r.file);
if strcmp(r.previewDisplay,'editor')
    t.assertTrue(bdIsLoaded(name) && strcmp(get_param(r.previewScope,'Open'),'on'));
    f=frame(r.previewScope); t.verifyTrue(isequaln(f.geometry,r.previewGeometry));
else
    t.assertEqual(r.previewDisplay,'image'); t.assertFalse(bdIsLoaded(name));
    viewer=findall(groot,'Type','figure','Tag',['SimuNanjuCanvas_' name]);
    t.assertTrue(isscalar(viewer) && isscalar(findall(viewer,'Type','image')));
    f=readWinner(r); t.verifyTrue(isequaln(f.geometry,r.previewGeometry));
end
end
function closeViewer(r)
[~,name]=fileparts(r.file);
if bdIsLoaded(name) && strcmp(get_param(name,'FileName'),r.file),close_system(name,0);end
delete(findall(groot,'Type','figure','Tag',['SimuNanjuCanvas_' name]));
end
function tf=isClear(rect,blocks,seg)
boxes=[blocks;min(seg(:,1:2),seg(:,3:4)) max(seg(:,1:2),seg(:,3:4))];
tf=~any(boxes(:,1)<rect(3) & boxes(:,3)>rect(1) & boxes(:,2)<rect(4) & boxes(:,4)>rect(2));
end
function goal=readWinner(r)
[~,name]=fileparts(r.file); assert(~bdIsLoaded(name));
v=load_system(r.file); view=onCleanup(@()close_system(v,0));
goal=frame(r.previewScope);assert(isequaln(r.metrics,simunanju.metrics.layoutMetrics(r.previewScope)));
end
function checkReplay(t,s,st,before)
after=frame(s); t.assertTrue(st.depth()==1 && contains(st.peekUndoName(),'一键综合布局'));
            t.verifyTrue(isequaln(before.semantic,after.semantic) && ~isequaln(before,after));
st.undo(); t.verifyTrue(st.depth()==0 && isequaln(before,frame(s)));
st.redo(); t.verifyTrue(st.depth()==1 && isequaln(after,frame(s)));
end
