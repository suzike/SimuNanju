function test_quiet_channels()
%TEST_QUIET_CHANNELS Separate independent runs without changing connectivity.
folder=tempname; mkdir(folder); cleanup=onCleanup(@()rmdir(folder,'s'));
state=rng; restore=onCleanup(@()rng(state));
oldPath=path; paths=onCleanup(@()path(oldPath));
[~,tag]=fileparts(folder); id=tag(end-11:end);
checkChannels(folder,['snj_lane_' id]);
checkBlocked(folder,['snj_stop_' id]);
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos'); addpath(demos,'-end');
for d=dir(fullfile(demos,'*.sldd')).',copyfile(fullfile(d.folder,d.name),folder);end
checkDemo(demos,folder,['snj_car_' id],'slrgex_sf_car');
checkDemo(demos,folder,['snj_fuel_' id],'slrgex_fuelsys');
end

function checkChannels(folder,s)
h=new_system(s,'Model','ErrorIfShadowed'); owner=onCleanup(@()close_system(h,0));
% Both nets turn down; top-to-bottom order agrees at both ends. Install
% the second run by handle, so snapping cannot turn it into a branch.
a=makeWire(s,'A',80,230,220); b=makeWire(s,'B',140,290,330);
p=get_param(b,'Points');p(2:3,1)=220;set_param(b,'Points',p);
set_param(a,'Name','keep_signal','Tag','keep_tag','Description','keep_description');
args={'OpenPreview',false,'Mode',"refine",'Strategies',"quiet-channels"};
base=simunanju.metrics.layoutMetrics(s);
assert(base.numSignalLines==2 && base.numCrossings==0 && base.totalTooSmallLineLineDistance>0);
[sem,geo,tree]=simunanju.layout.diagramSignature(s);
% A still-unsaved diagram is a separate copy path and coordinate system.
live=simunanju.previewCurrentDiagram(s,args{:},'OutputDir',folder);
assert(live.accepted && live.routingOnly && live.metrics.totalTooSmallLineLineDistance==0,'%s',live.reason);
verifyApply(s,live,sem,geo,tree); assert(isempty(get_param(h,'FileName')) && strcmp(get_param(h,'Dirty'),'on'));
file=fullfile(folder,[s '.slx']); save_system(h,file);clear owner
h=load_system(file);owner=onCleanup(@()close_system(h,0));
[sem,geo,tree]=simunanju.layout.diagramSignature(s); crc=Simulink.getFileChecksum(file);
target=fullfile(folder,'preview'); flags=[args {'OutputDir',target,'ForceReevaluate',true}];
partial=simunanju.previewLayout(s,flags{:},'Selection',"A");
assert(~partial.accepted && isempty(partial.file) && ~isfolder(target));
stop=simunanju.previewLayout(s,flags{:},'IsCancelled',@()true);
assert(stop.cancelled && isempty(stop.file) && ~isfolder(target));
r=simunanju.previewLayout(s,flags{:}); assert(r.accepted && r.stability.verified,'%s',r.reason);
assert(r.metrics.totalTooSmallLineLineDistance==0 && r.metrics.numCrossings==0 && r.metrics.numBends==base.numBends);
v=load_system(r.file); viewer=onCleanup(@()close_system(v,0));
[~,g1]=simunanju.layout.diagramSignature(r.previewScope);
again=simunanju.previewLayout(r.previewScope,flags{:});
assert(~again.accepted && ~again.cancelled && isempty(again.file)); clear viewer
repeat=simunanju.previewLayout(s,flags{:}); assert(repeat.accepted);
v=load_system(repeat.file); viewer=onCleanup(@()close_system(v,0));
[~,g2]=simunanju.layout.diagramSignature(repeat.previewScope);assert(isequaln(g1,g2));clear viewer
verifyApply(s,r,sem,geo,tree); assert(strcmp(crc,Simulink.getFileChecksum(file)));
end

function line=makeWire(s,name,ys,yd,x)
add_block('built-in/Constant',[s '/' name],'Position',[40 ys-10 70 ys+10]);
add_block('built-in/Terminator',[s '/' name 'End'],'Position',[440 yd-10 460 yd+10]);
line=add_line(s,[name '/1'],[name 'End/1'],'autorouting','off');
p=get_param(line,'Points'); set_param(line,'Points',[p(1,:);x p(1,2);x p(end,2);p(end,:)]);
end

function checkBlocked(folder,s)
h=new_system(s,'Model','ErrorIfShadowed'); owner=onCleanup(@()close_system(h,0));
% At x=220 the two nets are coincident. Their sink order is reversed: a
% separation cannot erase the inversion by hiding it on another elbow.
makeWire(s,'A',80,290,220); b=makeWire(s,'B',140,230,330);
p=get_param(b,'Points');p(2:3,1)=220;set_param(b,'Points',p);
n=Simulink.Annotation(s,'do not cross');n.Position=[250 155 390 200];
file=fullfile(folder,[s '.slx']);save_system(h,file);clear owner
h=load_system(file);owner=onCleanup(@()close_system(h,0));
[s0,g0,b0]=simunanju.layout.diagramSignature(s); before=simunanju.metrics.layoutMetrics(s);
assert(before.numCrossings==0 && before.totalTooSmallLineLineDistance>0);
r=simunanju.previewLayout(s,'Mode','refine','Strategies',"quiet-channels",'OutputDir',folder,'OpenPreview',false,'ForceReevaluate',true);
[s1,g1,b1]=simunanju.layout.diagramSignature(s);
assert(~r.accepted && isempty(r.file) && isequaln(s0,s1) && isequaln(g0,g1) && isequal(b0,b1));
end

function checkDemo(demos,folder,s,name)
f=fullfile(folder,[s '.slx']); assert(~bdIsLoaded(s));copyfile(fullfile(demos,[name '.slx']),f);fileattrib(f,'+w');
h=load_system(f);owner=onCleanup(@()close_system(h,0)); blocks=find_system(s,'SearchDepth',1,'Type','block');rng(7,'twister');
for k=1:numel(blocks)
    p=get_param(blocks{k},'Position'); xy=[20+round(rand*900) 20+round(rand*700)];
    set_param(blocks{k},'Position',[xy xy+p(3:4)-p(1:2)]);
end
save_system(h,'SaveDirtyReferencedModels','off');clear owner
h=load_system(f);owner=onCleanup(@()close_system(h,0));
args={'OutputDir',folder,'OpenPreview',false,'ForceReevaluate',true};
seed=simunanju.previewLayout(s,args{:});
assert(seed.accepted && ~any(strcmp({seed.trials.strategy},'quiet-channels')),'%s',seed.reason);
v=load_system(seed.file);viewer=onCleanup(@()close_system(v,0));
sys=seed.previewScope; crc=Simulink.getFileChecksum(seed.file);
[sem,geo,tree]=simunanju.layout.diagramSignature(sys);
a=simunanju.metrics.layoutMetrics(sys);
r=simunanju.previewLayout(sys,args{:},'Mode','refine','Strategies',"quiet-channels");
hasSeedDefect=a.totalTooSmallLineLineDistance>0 || ...
    (isfinite(a.numSelfCrossingFeedbackLoops) && a.numSelfCrossingFeedbackLoops>0);
if r.accepted
    assert(r.stability.verified && r.routingOnly && strcmp(r.strategy,'quiet-channels'),'%s',strjoin({r.trials.reason},'; '));
    b=r.metrics;assert(b.numCrossings<=a.numCrossings && b.numBends<=a.numBends && b.totalTooSmallLineLineDistance<=a.totalTooSmallLineLineDistance);
    if strcmp(name,'slrgex_sf_car')
        assert(b.numSelfCrossingFeedbackLoops<=a.numSelfCrossingFeedbackLoops && ...
            (b.numSelfCrossingFeedbackLoops<a.numSelfCrossingFeedbackLoops || b.numCrossings<a.numCrossings));
    else
        assert(b.totalTooSmallLineLineDistance<=a.totalTooSmallLineLineDistance && ...
            b.numSelfCrossingFeedbackLoops<=a.numSelfCrossingFeedbackLoops);
        assert(b.numCrossings<a.numCrossings && b.totalLineLength<=1.03*a.totalLineLength && b.layoutArea<=1.05*a.layoutArea);
    end
else
    % quiet-channels is a targeted lane edit. When its lane pattern does not
    % apply it must be an honest no-op; the synthetic channel fixture above
    % covers its actual edit and writeback/undo path. Any remaining measured
    % defect must still be removed by the default refine portfolio below.
    b=a;
end
% The menu uses the default refine portfolio. A prior winner in the SAME
% sweep can move a block; do not label that whole transaction wire-only.
menu=simunanju.previewLayout(sys,args{:},'Mode','refine');
needsPortfolioFix=hasSeedDefect && ~r.accepted;
if needsPortfolioFix
    assert(menu.accepted && menu.stability.verified, ...
        '%s default refine did not remove the measured target defect: near=%g FB=%g', ...
        name,a.totalTooSmallLineLineDistance,a.numSelfCrossingFeedbackLoops);
end
if menu.accepted
    assert(menu.stability.verified && menu.metrics.numCrossings<=b.numCrossings && ...
        menu.metrics.numBends<=b.numBends && ...
        menu.metrics.totalTooSmallLineLineDistance<=b.totalTooSmallLineLineDistance && ...
        menu.metrics.numSelfCrossingFeedbackLoops<=b.numSelfCrossingFeedbackLoops,'%s',menu.reason);
    if needsPortfolioFix
        fbImproved=isfinite(a.numSelfCrossingFeedbackLoops) && ...
            menu.metrics.numSelfCrossingFeedbackLoops<a.numSelfCrossingFeedbackLoops;
        assert(menu.metrics.totalTooSmallLineLineDistance<a.totalTooSmallLineLineDistance || fbImproved, ...
            '%s default refine accepted without reducing the measured target defect.',name);
    end
    ctx=simunanju.Context(sys);ap=simunanju.applyLayoutInPlace(menu,ctx);
    assert(ap.undo && (~menu.routingOnly || ap.movedBlocks==0));
    st=ctx.undoStack();st.undo();
end
if ~r.accepted && menu.accepted, b=menu.metrics; end
% Undo restores geometry, not necessarily the clean bit. Reopen our own
% unchanged seed before exercising the independent routing-only preview.
clear viewer
v=load_system(seed.file);viewer=onCleanup(@()close_system(v,0));
if r.accepted, verifyApply(sys,r,sem,geo,tree); end
assert(strcmp(crc,Simulink.getFileChecksum(seed.file)));
clear viewer
fprintf('PASS %s: X %d->%d B %d->%d near %g->%g FB %g->%g, exact undo/redo.\n',name,a.numCrossings,b.numCrossings,a.numBends,b.numBends,a.totalTooSmallLineLineDistance,b.totalTooSmallLineLineDistance,a.numSelfCrossingFeedbackLoops,b.numSelfCrossingFeedbackLoops);
if strcmp(name,'slrgex_sf_car') && batchStartupOptionUsed && ...
        isequaln(simunanju.layoutPreferences(),simunanju.layoutPreferences('defaults'))
    checkSuccessiveActions(s,f);
end
end

function checkSuccessiveActions(s,file)
% No save between the two menu actions. A Chart cannot be copied from the
% dirty model; the ONLY eligible routing seed is the exact prior Auto result.
[sem,g0]=simunanju.layout.diagramSignature(s); hash=Simulink.getFileChecksum(file);
ctx=simunanju.Context(s); st=ctx.undoStack(); depth=st.depth();
auto=simunanju.actions.AutoLayout(); refine=simunanju.actions.RefineLayout();
auto.run(ctx); [~,g1]=simunanju.layout.diagramSignature(s);
assert(st.depth()==depth+1 && strcmp(get_param(s,'Dirty'),'on'));
refine.run(ctx); [s2,g2]=simunanju.layout.diagramSignature(s); q=simunanju.metrics.layoutMetrics(s);
assert(isequaln(sem,s2) && isequaln(g1.positions,g2.positions));
assert(q.numSelfCrossingFeedbackLoops==0 && strcmp(get_param(s,'Dirty'),'on'));
if st.depth()==depth+2
    st.undo(); [~,gu]=simunanju.layout.diagramSignature(s); assert(isequaln(gu,g1));
    st.undo(); [~,gu]=simunanju.layout.diagramSignature(s); assert(isequaln(gu,g0));
    st.redo(); st.redo(); [sr,gr]=simunanju.layout.diagramSignature(s);
    assert(isequaln(sem,sr) && isequaln(g2,gr));
end
assert(strcmp(hash,Simulink.getFileChecksum(file)));

% Verify on an independent copy that a manual edit after Auto is rejected
% by the session-local resume path.
copyFile=fullfile(fileparts(file),['snj_succ_' strrep(char(java.util.UUID.randomUUID),'-','') '.slx']);
copyfile(file,copyFile); fileattrib(copyFile,'+w');
h2=load_system(copyFile); s2=getfullname(h2);
cleanCopy=onCleanup(@()cleanupCopy(s2,copyFile)); %#ok<NASGU>
ctx2=simunanju.Context(s2); st2=ctx2.undoStack();
auto.run(ctx2); assert(st2.depth()==1 && strcmp(get_param(s2,'Dirty'),'on'));
source=[s2 '/Engine']; p=get_param(source,'Position');
set_param(source,'Position',p+[0 10 0 10]);
[~,edited]=simunanju.layout.diagramSignature(s2); refused='';
try
    refine.run(ctx2);
catch err
    refused=err.identifier;
end
[~,still]=simunanju.layout.diagramSignature(s2);
assert(strcmp(refused,'simunanju:preview:SourceChanged') && st2.depth()==1 && isequaln(edited,still));
assert(strcmp(hash,Simulink.getFileChecksum(file)));
fprintf('PASS successive actions: dirty Chart resume verified and stale edit rejected without saving.\n');
end

function cleanupCopy(s,file)
reg=simunanju.undo.ActionStack.registry(); if isKey(reg,s), remove(reg,s); end
if bdIsLoaded(s), close_system(s,0); end
if isfile(file), delete(file); end
end

function verifyApply(sys,r,sem,geo,tree)
[s0,g0,t0]=simunanju.layout.diagramSignature(sys); assert(isequaln(sem,s0)&&isequaln(geo,g0)&&isequal(tree,t0));
h=load_system(r.file); guard=onCleanup(@()close_system(h,0));
q=simunanju.metrics.layoutMetrics(r.previewScope);assert(isequaln(q,r.metrics));
assert(q.numBlockOverlaps==0 && q.numLinesCrossingBlocks==0 && q.numNonOrthogonalSegments==0);
[~,goal]=simunanju.layout.diagramSignature(r.previewScope);clear guard
lines=@()sort(find_system(sys,'SearchDepth',1,'FindAll','on','Type','line')); ids=lines();
ctx=simunanju.Context(sys); st=ctx.undoStack(); depth=st.depth();a=simunanju.applyLayoutInPlace(r,ctx);
[s,g,t]=simunanju.layout.diagramSignature(sys);
assert(a.undo && st.depth()==depth+1 && a.movedBlocks==0 && isequaln(sem,s) && isequal(tree,t) && isequal(ids,lines()));
assert(isequal(geo.positions,g.positions) && isequal(geo.orientations,g.orientations));
if strcmp(r.kind,'full-model'),assert(isequaln(goal,g));end
st.undo(); [su,gu,tu]=simunanju.layout.diagramSignature(sys); assert(isequaln(sem,su)&&isequaln(geo,gu)&&isequal(tree,tu));
st.redo(); [sr,gr,tr]=simunanju.layout.diagramSignature(sys); assert(isequaln(s,sr)&&isequaln(g,gr)&&isequal(t,tr)&&isequal(ids,lines()));
st.undo();
end
