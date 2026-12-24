function test_two_sided_fans()
%TEST_TWO_SIDED_FANS Exercise the public preview/apply path on a real mixed fan.
folder=tempname; mkdir(folder); cleanup=onCleanup(@()rmdir(folder,'s')); %#ok<NASGU>
[~,id]=fileparts(folder); mdl=['snj_mixed_' id(end-11:end)]; f=fullfile(folder,[mdl '.slx']);
checkInterleavedFan(folder,['snj_split_' id(end-11:end)]);
source=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos','slrgex_vdp.slx');
assert(isfile(source) && ~bdIsLoaded(mdl)); copyfile(source,f); fileattrib(f,'+w');
rstate=rng; restore=onCleanup(@()rng(rstate)); %#ok<NASGU>
h=load_system(f); owner=onCleanup(@()close_system(h,0));
blocks=find_system(mdl,'SearchDepth',1,'Type','block'); rng(7,'twister');
for k=1:numel(blocks)
    p=get_param(blocks{k},'Position'); xy=[20+round(rand*900) 20+round(rand*700)];
    set_param(blocks{k},'Position',[xy xy+p(3:4)-p(1:2)]);
end
save_system(h,f,'SaveDirtyReferencedModels','off'); clear owner
h=load_system(f); owner=onCleanup(@()close_system(h,0)); %#ok<NASGU>
args={'OutputDir',folder,'OpenPreview',false,'ForceReevaluate',true};
seed=simunanju.previewLayout(mdl,args{:});
assert(seed.accepted && ~any(strcmp({seed.trials.strategy},'fan-two-sided')), ...
    'The opt-in strategy must not be used to construct its own seed.');
p=load_system(seed.file); closeSeed=onCleanup(@()close_system(p,0)); %#ok<NASGU>
sys=seed.previewScope; checksum=Simulink.getFileChecksum(seed.file);
[sem,geom,tree]=simunanju.layout.diagramSignature(sys);
before=simunanju.metrics.layoutMetrics(sys);
assert(before.numBranchPoints>1 && before.numSelfCrossingFeedbackLoops==0, ...
    'Off-cycle legs of the fan must not be treated as a self-crossing loop.');
polish=[args {'Strategies',"fan-two-sided",'Mode',"refine"}];
if before.numCrossings==0
    % The native default pipeline now solves this small demo completely.
    % The synthetic interleaved fan below still exercises routing, apply and
    % undo; here the opt-in candidate must remain an honest no-op.
    stop=simunanju.previewLayout(sys,polish{:},'IsCancelled',@()true);
    assert(stop.cancelled && isempty(stop.file));
    r=simunanju.previewLayout(sys,polish{:});
    assert(~r.accepted && isempty(r.file) && isequal(before,r.metrics));
    assert(strcmp(checksum,Simulink.getFileChecksum(seed.file)));
    fprintf('PASS vdp fan: already 0 crossings; opt-in correctly stayed a no-op.\n');
    return;
end
partial=simunanju.previewLayout(sys,polish{:},'Selection',"x1");
assert(~partial.accepted && isempty(partial.file),'Partial selection widened to the whole layer.');
stop=simunanju.previewLayout(sys,polish{:},'IsCancelled',@()true);
assert(stop.cancelled && isempty(stop.file));
r=simunanju.previewLayout(sys,polish{:});
assert(r.accepted && r.stability.verified && strcmp(r.strategy,'fan-two-sided'),'%s',r.reason);
assert(isequaln(sem,simunanju.layout.diagramSignature(sys)) && strcmp(get_param(p,'Dirty'),'off'));
ctx=simunanju.Context(sys); st=ctx.undoStack(); depth=st.depth();
a=simunanju.applyLayoutInPlace(r,ctx); m=simunanju.metrics.layoutMetrics(sys);
[s,g,t]=simunanju.layout.diagramSignature(sys);
assert(a.undo && st.depth()==depth+1 && a.movedBlocks==0 && isequaln(s,sem) && isequal(t,tree));
assert(isequal(g.positions,geom.positions) && isequal(g.orientations,geom.orientations));
assert(m.numCrossings==0 && m.numBends<=before.numBends && m.totalLineLength<=before.totalLineLength ...
    && m.layoutArea<=before.layoutArea && m.totalTooSmallLineLineDistance==0);
assert(m.numBlockOverlaps==0 && m.numLinesCrossingBlocks==0 && m.numNonOrthogonalSegments==0);
st.undo(); [su,gu,tu]=simunanju.layout.diagramSignature(sys);
assert(isequaln(su,sem) && isequaln(gu,geom) && isequal(tu,tree));
st.redo(); [sr,gr,tr]=simunanju.layout.diagramSignature(sys);
assert(isequaln(sr,s) && isequaln(gr,g) && isequal(tr,t) && strcmp(checksum,Simulink.getFileChecksum(seed.file)));
fprintf('PASS mixed fan: crossings %d -> %d, bends %d -> %d, length %.0f -> %.0f, unchanged tree, exact undo/redo.\n', ...
    before.numCrossings,m.numCrossings,before.numBends,m.numBends,before.totalLineLength,m.totalLineLength);
end

function checkInterleavedFan(folder,s)
% The outer split drives R2 and a subtree feeding BOTH sides. Only the
% right-hand split must move to clear C -> Other, not the two left leaves.
h=new_system(s,'Model','ErrorIfShadowed'); owner=onCleanup(@()close_system(h,0));
add_block('built-in/Constant',[s '/S'],'Position',[180 90 220 110]);
add_block('built-in/Constant',[s '/C'],'Position',[280 155 300 175]);
names={'R1','R2','L1','L2','Other'};
rect=[500 90 520 110;500 210 520 230;130 160 150 180;130 200 150 220;400 155 420 175];
pin=zeros(numel(names),2);
for k=1:numel(names)
    b=add_block('built-in/Terminator',[s '/' names{k}],'Position',rect(k,:));
    pin(k,:)=get_param(get_param(b,'PortHandles').Inport,'Position');
end
add_line(s,'S/1','R1/1','autorouting','off');
add_line(s,[470 100;470 40;80 40;80 210;pin(4,:)]);
add_line(s,[80 170;pin(3,:)]);
add_line(s,[350 100;350 220;pin(2,:)]);
add_line(s,'C/1','Other/1','autorouting','off');
set_param(get_param(get_param([s '/S'],'PortHandles').Outport,'Line'),'Name','mixed_signal');
f=fullfile(folder,[s '.slx']); save_system(h,f); clear owner
h=load_system(f); owner=onCleanup(@()close_system(h,0)); %#ok<NASGU>
[sem,geo,tree]=simunanju.layout.diagramSignature(s); fixed=leafPoints(s,names(3:5));
b=simunanju.metrics.layoutMetrics(s);
assert(b.numBranchPoints==3 && b.numCrossings==1 && b.numSignalLines==8);
r=simunanju.previewLayout(s,'OutputDir',folder,'OpenPreview',false, ...
    'Strategies',"fan-two-sided",'ForceReevaluate',true);
assert(r.accepted && r.metrics.numCrossings==0 && r.metrics.numBends==b.numBends,'%s',r.reason);
v=load_system(r.file); view=onCleanup(@()close_system(v,0)); %#ok<NASGU>
[a,g,t]=simunanju.layout.diagramSignature(r.previewScope);
assert(isequaln(sem,a) && isequal(geo.positions,g.positions) && isequal(tree,t));
assert(isequal(fixed,leafPoints(r.previewScope,names(3:5))),'Unrelated wire or opposite leaves moved.');
ctx=simunanju.Context(s); st=ctx.undoStack();
ap=simunanju.applyLayoutInPlace(r,ctx);
assert(ap.undo && ~ap.lineTreeRegrouped && ap.movedBlocks==0);
[s1,g1,t1]=simunanju.layout.diagramSignature(s);
assert(isequaln(a,s1) && isequaln(g,g1) && isequal(t,t1));
st.undo(); [su,gu,tu]=simunanju.layout.diagramSignature(s);
assert(isequaln(sem,su) && isequaln(geo,gu) && isequal(tree,tu));
st.redo(); [sr,gr,tr]=simunanju.layout.diagramSignature(s);
assert(isequaln(a,sr) && isequaln(g,gr) && isequal(t,tr));
end

function pts=leafPoints(sys,names)
pts=cell(size(names));
for k=1:numel(names)
    ph=get_param([sys '/' names{k}],'PortHandles');
    pts{k}=get_param(get_param(ph.Inport,'Line'),'Points');
end
end
