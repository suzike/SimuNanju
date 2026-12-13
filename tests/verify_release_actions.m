function rows=verify_release_actions(outDir,subset)
%VERIFY_RELEASE_ACTIONS Positive cases through the registered Actions, not just ops.
% Run the non-dialog actions in an isolated batch. For the remaining entry
% use verify_release_actions(tempname,"layoutSettings") on a desktop.
arguments
    outDir (1,1) string = string(tempname)
    subset string = "batch"
end
here=fileparts(mfilename('fullpath')); root=fileparts(here);
old=path; cleanup=onCleanup(@()path(old)); addpath(root,here,fullfile(here,'helpers'),'-begin');
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');addpath(demos,'-end');
assert(strcmp(version('-release'),'2023b') && startsWith(which('simunanju.actions.registry'),root));
list=simunanju.actions.registry(); ids=arrayfun(@(a)string(a.id()),list);
assert(numel(ids)==38 && numel(unique(ids))==numel(ids));
if isequal(subset,"batch"),subset=ids(ids~="layoutSettings");end
assert(~isempty(subset) && all(ismember(subset,ids)) && numel(unique(subset))==numel(subset));
assert(batchStartupOptionUsed || isequal(subset,"layoutSettings"),'Run model checks in a separate -batch process.');
[record,work]=startTestEvidence(outDir,'action_checks');
fixture='';
if any(subset~="layoutSettings")
    [m,~]=make_complex_fixture(work,24); fixture=get_param(m,'FileName'); close_system(m,0);
end
rows=struct([]);
for k=1:numel(subset)
    id=subset(k); a=list(ids==id); meta=a.metadata(); clock=tic;
    row=struct('action',char(id),'label',meta.labelZH,'ok',false,'seconds',0,'proof','','errorId','','message','');
    try
        if id=="layoutSettings"
            row.proof=checkSettings(a);
        elseif ismember(id,["autoLayout","refineLayout","completeLayout"])
            row.proof=checkLayout(a,demos,work);
        else
            row.proof=checkAction(a,fixture,work);
        end
        row.ok=true;
    catch err
        row.errorId=err.identifier;row.message=getReport(err,'extended','hyperlinks','off');fprintf(2,'%s\n',row.message);
    end
    row.seconds=toc(clock); rows=[rows;row]; %#ok<AGROW>
    record(rows,k==numel(subset));fprintf('ACTION %d %s %.2fs %s\n',row.ok,id,row.seconds,row.proof);
end
fprintf('POSITIVE ACTIONS %d/%d\n',nnz([rows.ok]),numel(rows));
assert(all([rows.ok]),'simunanju:test:Actions','Failed: %s',strjoin({rows(~[rows.ok]).action},', '));
end

function proof=checkSettings(a)
assert(usejava('desktop'),'A real desktop is required.');
tag='SimuNanju_LayoutSettingsDialog'; assert(isempty(findall(groot,'Tag',tag)),'Settings are already open.');
old=simunanju.layoutPreferences(); [~,id]=fileparts(tempname);name=['snj_ui_' id(end-10:end)];
h=new_system(name,'Model','ErrorIfShadowed');owner=onCleanup(@()finish(h,name));
ctx=simunanju.Context(name);assert(a.isEnabled(ctx));a.run(ctx);drawnow
win=findall(groot,'Tag',tag); assert(isscalar(win)); dismiss=onCleanup(@()delete(win));
assert(strcmp(win.Visible,'on'));a.run(ctx);assert(isequal(win,findall(groot,'Tag',tag)));clear dismiss
test_layout_preferences();assert(isequaln(old,simunanju.layoutPreferences()) && ctx.undoStack().depth()==0);
proof='Visible singleton dialog, cancel, close, defaults and edited settings with mock writer';
end

function proof=checkLayout(a,demos,work)
[file,files]=diagnosticCopy(fullfile(demos,'slrgex_vdp.slx'),true); %#ok<ASGLU>
h=load_system(file); s=getfullname(h); owner=onCleanup(@()finish(h,s));
if strcmp(a.id(),'refineLayout')
    r=simunanju.previewLayout(s,'OpenPreview',false,'OutputDir',work,'ForceReevaluate',true);assert(r.accepted,r.reason);
    clear owner
    file=r.file; h=load_system(file); s=getfullname(h); owner=onCleanup(@()finish(h,s));
end
ctx=simunanju.Context(s); st=ctx.undoStack(); before=frame(s); q0=simunanju.metrics.layoutMetrics(s);
hash=Simulink.getFileChecksum(file); assert(a.isEnabled(ctx)); a.run(ctx);
after=frame(s); q1=simunanju.metrics.layoutMetrics(s);
assert(st.depth()==1 && isequaln(before.sem,after.sem) && ~isequaln(before.geo,after.geo) && ...
    simunanju.metrics.qualityGate(q0,q1),'No accepted live layout.');
st.undo();assert(isequaln(frame(s),before));st.redo();assert(isequaln(frame(s),after));
assert(strcmp(hash,Simulink.getFileChecksum(file)));
proof=sprintf('vdp live write + undo/redo, crossings %d->%d, bends %d->%d',q0.numCrossings,q1.numCrossings,q0.numBends,q1.numBends);
end

function proof=checkAction(a,fixture,work)
[file,files]=diagnosticCopy(fixture,false); %#ok<ASGLU>
h=load_system(file);m=getfullname(h);owner=onCleanup(@()finish(h,m));hash=Simulink.getFileChecksum(file);
id=string(a.id()); s=[m '/Bench']; add_block('built-in/SubSystem',s,'Position',[40 620 190 730]);
[sel,opts,lines,layer]=prepare(s,id,work); ctx=simunanju.Context(layer,sel);ctx.Options=opts;ctx.SelectedLines=lines;
st=ctx.undoStack(); before=treeFrame(s); sibling=frame([m '/Tracking/ChannelBank']);
assert(st.depth()==0 && ~st.canRedo());
if ismember(id,["undoLastEdit","redoLastEdit"])
    simunanju.ops.moveBlock(ctx,get_param([s '/A'],'Handle'),[100 140 150 180]);
    goal=treeFrame(s);assert(~isequaln(before,goal));
    if id=="redoLastEdit",st.undo();end
    assert(a.isEnabled(ctx));a.run(ctx);
    if id=="redoLastEdit",assert(isequaln(treeFrame(s),goal));else,assert(isequaln(treeFrame(s),before));end
    proof='Replayed a real geometry command on its original diagram';
else
    assert(a.isEnabled(ctx),'Action disabled in its positive fixture.'); a.run(ctx);
    after=treeFrame(s);
    if ismember(id,["highlightSources","jumpSource","jumpDestinations","clearHighlights","findSignalByName", ...
            "generateSignaturePdf","effectiveRelationshipPdf"])
        assert(st.depth()==0 && isequaln(before,after),'Read-only action edited the diagram.');
        proof=checkReadOnly(id,s,opts);
    else
        assert(st.depth()==1 && ~isequaln(before,after),'No effective edit registered.');
        checkEffect(id,s);
        st.undo(); checkRestored(before,treeFrame(s),id);assert(st.depth()==0 && st.canRedo());
        st.redo();checkRestored(after,treeFrame(s),id);checkEffect(id,s);
        st.undo();checkRestored(before,treeFrame(s),id);
        proof='Action.run: effective write, undo, redo, second undo and sibling guard';
    end
end
assert(isequaln(sibling,frame([m '/Tracking/ChannelBank'])) && strcmp(hash,Simulink.getFileChecksum(file)));
end

function [sel,opts,lines,layer]=prepare(s,id,work)
sel={};opts=struct();lines=[];layer=s;
switch id
    case {"arrangePortBlocks","moveInterface","autoConnect","mergeSubsystems","breakSubsystem"}
        makePair(s); sel={[s '/Left']};
        switch id
            case "autoConnect"
                delete_line(s,'Left/1','Right/1');
            case "mergeSubsystems"
                sel={[s '/Left'],[s '/Right']};opts.IntoIndex=1;
            case "moveInterface"
                opts=struct('Direction','in','Order',[2 1]);
            case "arrangePortBlocks"
                layer=[s '/Left']; sel={};
        end
    case {"addCrossHierarchySignal","addInputFromHigherLevel","addOutputUpToHigherLevel","moveBlocksUp","moveBlocksDown","splitSubsystem"}
        sub=[s '/Left'];other=[s '/Right'];add_block('built-in/SubSystem',sub);add_block('built-in/SubSystem',other);
        add_block('built-in/Gain',[sub '/Inner'],'Position',[80 80 120 110]);
        add_block('built-in/Gain',[other '/Sink'],'Position',[240 100 290 140]);
        layer=sub;sel={[sub '/Inner']};
        switch id
            case "addCrossHierarchySignal",opts=struct('Name','Cross','Destination',[other '/Sink']);
            case "addInputFromHigherLevel",opts=struct('Name','Req','SourceLevel',s);sel={};
            case "addOutputUpToHigherLevel",opts=struct('Name','Ret','DestLevel',s);
            case "moveBlocksDown",layer=s;add_block('built-in/Gain',[s '/A']);sel={[s '/A']};opts.Target=sub;
            case "splitSubsystem"
                add_block('built-in/Gain',[sub '/Peer'],'Position',[200 80 240 110]);add_line(sub,'Inner/1','Peer/1');opts.Name='Split';
        end
    case {"createBus","mergeBusSelectors","splitBusSelector","splitBusSelectorByDestinations","createInMap"}
        for k=1:3
            add_block('built-in/Constant',sprintf('%s/C%d',s,k),'Position',[30 80*k 60 80*k+20]);
            add_block('built-in/Gain',sprintf('%s/D%d',s,k),'Position',[580 80*k 620 80*k+20]);
        end
        if id=="createBus"
            for k=1:3,l=add_line(s,sprintf('C%d/1',k),sprintf('D%d/1',k));set_param(l,'Name',sprintf('item%d',k));end
            sel={[s '/C1'],[s '/C2'],[s '/C3']};opts.Name='Triplet';return
        end
        add_block('built-in/BusCreator',[s '/BC'],'Inputs','3','Position',[180 60 220 270]);
        for k=1:3,l=add_line(s,sprintf('C%d/1',k),sprintf('BC/%d',k));set_param(l,'Name',sprintf('item%d',k));end
        if id=="createInMap"
            sub=[s '/Consumer'];add_block('built-in/SubSystem',sub);add_block('built-in/Inport',[sub '/Bus']);
            add_block('built-in/BusSelector',[sub '/Select'],'OutputSignals','item1,item3');
            add_line(s,'BC/1','Consumer/1');add_line(sub,'Bus/1','Select/1');sel={sub};return
        end
        add_block('built-in/BusSelector',[s '/BS'],'OutputSignals','item1,item2,item3','Position',[320 60 360 270]);
        add_line(s,'BC/1','BS/1');sel={[s '/BS']};
        if id=="mergeBusSelectors"
            set_param([s '/BS'],'OutputSignals','item1,item2');
            add_block('built-in/BusSelector',[s '/Extra'],'OutputSignals','item3','Position',[320 310 360 360]);
            add_line(s,'BC/1','Extra/1');add_line(s,'Extra/1','D3/1');sel{2}=[s '/Extra'];
        else
            add_line(s,'BS/3','D3/1');opts.AfterSignal=1;
        end
        add_line(s,'BS/1','D1/1');add_line(s,'BS/2','D2/1');
        add_block('built-in/Terminator',[s '/Tap'],'Position',[670 185 690 205]);
        add_line(s,'BS/2','Tap/1','autorouting','on');
    case "convertGotoFroms"
        add_block('built-in/Constant',[s '/A']);add_block('built-in/Gain',[s '/B']);
        add_block('built-in/Goto',[s '/Send'],'GotoTag','local');add_block('built-in/From',[s '/Receive'],'GotoTag','local');
        add_line(s,'A/1','Send/1');add_line(s,'Receive/1','B/1');sel={[s '/Send']};
    otherwise
        add_block('built-in/Inport',[s '/Input'],'Position',[30 65 60 85]);
        add_block('built-in/Gain',[s '/A'],'Position',[130 60 180 90]);
        add_block('built-in/Gain',[s '/B'],'Position',[320 140 370 170]);
        add_block('built-in/Outport',[s '/Output'],'Position',[550 145 580 165]);
        add_line(s,'Input/1','A/1'); l=add_line(s,'A/1','B/1','autorouting','on');set_param(l,'Name','named_alpha');
        add_line(s,'B/1','Output/1');sel={[s '/A']};
        switch id
            case {"highlightSources","jumpSource","adjustToSources"},sel={[s '/B']};
            case "clearHighlights",sel={};hilite_system([s '/A'],'find');
            case "findSignalByName",opts.Query='NAMED_alpha';sel={};
            case {"generateSignaturePdf","effectiveRelationshipPdf"}
                add_block('built-in/Gain',[s '/SidePeer'],'Position',[180 250 220 280]);add_line(s,'Input/1','SidePeer/1');
                opts.File=fullfile(work,[char(id) '.pdf']);sel={};
            case {"removeSignalBackward","removeSignalForward"},lines=l;sel={};
            case "renameSignalForward",lines=l;sel={};opts.NewName='updated_alpha';
            case "createSubsystem",sel={[s '/A'],[s '/B']};opts.Name='Wrapped';
            case "matchBlockSize"
                add_block('built-in/Constant',[s '/Long'],'Value','123456789.123456','Position',[30 280 50 300]);
                sel={[s '/Long']};opts.Padding=9;
        end
end
end

function makePair(s)
left=[s '/Left'];right=[s '/Right'];
add_block('built-in/SubSystem',left,'Position',[200 80 300 210]);add_block('built-in/SubSystem',right,'Position',[480 90 580 210]);
add_block('built-in/Inport',[left '/Demand'],'Port','1','Position',[50 180 80 194]);
add_block('built-in/Inport',[left '/Trim'],'Port','2','Position',[90 40 120 54]);
add_block('built-in/Sum',[left '/Sum'],'Inputs','++','Position',[230 95 260 145]);
add_block('built-in/Outport',[left '/Relay'],'Position',[390 115 420 129]);
add_line(left,'Demand/1','Sum/1');add_line(left,'Trim/1','Sum/2');add_line(left,'Sum/1','Relay/1');
add_block('built-in/Inport',[right '/Relay']);add_block('built-in/Gain',[right '/Stage']);
add_block('built-in/Outport',[right '/Response']);add_line(right,'Relay/1','Stage/1');add_line(right,'Stage/1','Response/1');
add_block('built-in/Constant',[s '/Request'],'Position',[30 40 60 60]);
add_block('built-in/Constant',[s '/Offset'],'Position',[30 190 60 210]);
add_block('built-in/Terminator',[s '/End'],'Position',[750 140 770 160]);
add_line(s,'Request/1','Left/1');add_line(s,'Offset/1','Left/2');add_line(s,'Left/1','Right/1');add_line(s,'Right/1','End/1');
end

function checkEffect(id,s)
switch id
    case 'arrangePortBlocks',q=simunanju.metrics.layoutMetrics([s '/Left']);assert(q.portBlockChecks.numIncorrectYOrder==0);
    case 'moveInterface',assert(strcmp(get_param([s '/Left/Trim'],'Port'),'1') && strcmp(source([s '/Left'],1),[s '/Offset']));
    case 'autoConnect',assert(strcmp(source([s '/Right'],1),[s '/Left']));
    case 'createSubsystem',assert(exists([s '/Wrapped/A']) && exists([s '/Wrapped/B']));
    case 'breakSubsystem',assert(~exists([s '/Left']) && exists([s '/Sum']));
    case 'mergeSubsystems',assert(~exists([s '/Right']) && exists([s '/Left/Stage']) && exists([s '/Left/Sum']));
    case 'moveBlocksUp',assert(exists([s '/Inner']) && ~exists([s '/Left/Inner']));
    case 'moveBlocksDown',assert(exists([s '/Left/A']) && ~exists([s '/A']));
    case 'splitSubsystem',assert(exists([s '/Split/Inner']) && ~exists([s '/Left/Inner']));
    case 'addCrossHierarchySignal',assert(exists([s '/Left/Cross']) && exists([s '/Right/Cross']) && strcmp(source([s '/Right/Sink'],1),[s '/Right/Cross']));
    case 'addInputFromHigherLevel',assert(exists([s '/Left/Req']) && strcmp(source([s '/Left'],1),[s '/Req']));
    case 'addOutputUpToHigherLevel',assert(exists([s '/Ret']) && strcmp(source([s '/Left/Ret'],1),[s '/Left/Inner']));
    case 'renameSignalForward',ph=get_param([s '/A'],'PortHandles');assert(strcmp(get_param(get_param(ph.Outport,'Line'),'Name'),'updated_alpha'));
    case {'removeSignalBackward','removeSignalForward'},assert(isempty(source([s '/B'],1)) && strcmp(source([s '/Output'],1),[s '/B']));
    case 'convertGotoFroms',assert(~exists([s '/Send']) && ~exists([s '/Receive']) && strcmp(source([s '/B'],1),[s '/A']));
    case 'createInMap',assert(strcmp(source([s '/Consumer/Select'],1),[s '/Consumer/InMap_Bus']));
    case 'createBus',assert(exists([s '/Triplet_Creator']) && strcmp(source([s '/D1'],1),[s '/Triplet_Selector']));
    case {'mergeBusSelectors','splitBusSelector','splitBusSelectorByDestinations'}
        selectors=find_system(s,'SearchDepth',1,'BlockType','BusSelector');
        expected=1+double(id=="splitBusSelector")+3*double(id=="splitBusSelectorByDestinations");assert(numel(selectors)==expected);
        [tap,pin]=source([s '/Tap'],1); signals=split(string(get_param(tap,'OutputSignals')),',');
        assert(strtrim(signals(pin))=="item2",'The shared bus element lost its second receiver.');
        for k=1:3
            [src,index]=source(sprintf('%s/D%d',s,k),1); labels=split(string(get_param(src,'OutputSignals')),',');
            assert(strtrim(labels(index))=="item"+k,'Selector changed destination %d.',k);
        end
    case 'matchBlockSize',p=get_param([s '/Long'],'Position');assert(p(3)-p(1)>20);
    case {'straightenLines','adjustToSources','adjustToDestinations'}
        a=get_param([s '/A'],'Position');b=get_param([s '/B'],'Position');assert(abs(mean(a([2 4]))-mean(b([2 4])))<=1);
    otherwise,error('No action-specific assertion for %s.',id);
end
end
function proof=checkReadOnly(id,s,opts)
switch id
    case {'highlightSources','jumpSource'},assert(strcmp(get_param([s '/A'],'HiliteAncestors'),'find'));
    case 'jumpDestinations',assert(strcmp(get_param([s '/B'],'HiliteAncestors'),'find'));
    case 'clearHighlights',assert(strcmp(get_param([s '/A'],'HiliteAncestors'),'none'));
    case 'findSignalByName'
        ph=get_param([s '/A'],'PortHandles');assert(strcmp(get_param(get_param(ph.Outport,'Line'),'HiliteAncestors'),'find'));
    otherwise
        d=dir(opts.File);assert(isscalar(d) && d.bytes>1000);
        f=fopen(opts.File,'r'); owner=onCleanup(@()fclose(f));assert(strcmp(fread(f,5,'*char').','%PDF-'));
        proof=sprintf('Read-only PDF: %d bytes',d.bytes);return
end
proof='Verified find highlight state and read-only model';
end
function tf=exists(path)
tf=getSimulinkBlockHandle(path)>0;
end
function [path,index]=source(b,k)
ph=get_param(b,'PortHandles');l=get_param(ph.Inport(k),'Line');path='';index=0;if l<=0,return;end
while get_param(l,'LineParent')>0,l=get_param(l,'LineParent');end
sp=get_param(l,'SrcPortHandle');path=get_param(sp,'Parent');index=get_param(sp,'PortNumber');
end
function frames=treeFrame(s)
subs=sort(find_system(s,'FollowLinks','off','LookUnderMasks','none','BlockType','SubSystem'));
frames=cell(numel(subs),1);
for k=1:numel(subs),frames{k}=frame(subs{k});end
end
function f=frame(s)
f.scope=s;[f.sem,f.geo]=simunanju.layout.diagramSignature(s);
end
function checkRestored(expected,actual,id)
assert(isequal(size(expected),size(actual)),'Different hierarchy after replay of %s.',id);
for k=1:numel(actual)
    a=actual{k};e=expected{k};
    assert(strcmp(a.scope,e.scope) && isequaln(e.sem,a.sem),'Semantics differ in %s after replay of %s.',a.scope,id);
    if ismember(id,["arrangePortBlocks","straightenLines","adjustToSources","adjustToDestinations","matchBlockSize"])
        assert(isequaln(a.geo.positions,e.geo.positions),'Block placement changed on replay.');
    end
end
end
function finish(h,m)
if ishandle(h) && strcmp(getfullname(h),m),close_system(h,0);end
reg=simunanju.undo.ActionStack.registry(); names=keys(reg); owned=names(strcmp(names,m) | startsWith(names,[m '/']));
if ~isempty(owned),remove(reg,owned);end
end
