function test_joint_terminals()
%TEST_JOINT_TERMINALS Exercise the opt-in Auto pass, never its own benchmark seed.
folder=tempname; mkdir(folder); clean=onCleanup(@()rmdir(folder,'s'));
[~,tag]=fileparts(folder); tag=tag(end-11:end);
checkPair(['snj_pair_' tag],folder);
checkFixed(['snj_fixed_' tag],folder);
checkTap(folder);
end

function checkPair(s,folder)
% Two independent producers are in the opposite order from their Mux pins.
% A fixed external interface and an unrelated pass-through guard the frame.
h=new_system(s,'Model','ErrorIfShadowed'); owner=onCleanup(@()close_system(h,0));
add_block('built-in/Constant',[s '/A'],'Position',[60 70 90 90],'ShowName','off');
add_block('built-in/Constant',[s '/B'],'Position',[60 230 90 250],'ShowName','off');
add_block('built-in/Mux',[s '/Join'],'Position',[430 40 440 280],'Inputs','2');
add_block('built-in/Outport',[s '/Output'],'Position',[570 150 600 170]);
add_line(s,'Join/1','Output/1','autorouting','on');
a=connect(s,'A/1','Join/2',200); connect(s,'B/1','Join/1',290);
set_param(a,'Name','keep_A','Tag','source_tag','Description','input two');
p=get_param([s '/A'],'PortHandles');set_param(p.Outport,'DataLogging','on','TestPoint','on');
f=fullfile(folder,[s '.slx']);save_system(h,f);clear owner
h=load_system(f);owner=onCleanup(@()close_system(h,0));
[sem,geo,tree]=simunanju.layout.diagramSignature(s);hash=Simulink.getFileChecksum(f);
base=simunanju.metrics.layoutMetrics(s);assert(base.numCrossings==1 && base.numBends>=4);
args={'OutputDir',fullfile(folder,'pair'),'OpenPreview',false,'ForceReevaluate',true,'Strategies',"joint-terminals"};
r=simunanju.previewLayout(s,args{:},'Selection',"A");
assert(~r.accepted && r.restricted && isempty(r.file));
r=simunanju.previewLayout(s,args{:},'IsCancelled',@()true);assert(r.cancelled && isempty(r.file));
why='';
try
    simunanju.previewLayout(s,args{:},'Mode','refine');
catch err
    why=err.identifier;
end
assert(strcmp(why,'simunanju:preview:Mode') && ~isfolder(fullfile(folder,'pair')));
r=simunanju.previewLayout(s,args{:});assert(r.accepted && ~r.routingOnly && r.stability.verified,'%s',trialText(r));
assert(r.metrics.numCrossings==0 && r.metrics.numBends==0 && r.metrics.totalLineLength<base.totalLineLength);
v=load_system(r.file); view=onCleanup(@()close_system(v,0));
[sv,gv,tv]=simunanju.layout.diagramSignature(r.previewScope);
assert(isequaln(sv,sem) && isequal(tv,tree) && isequaln(simunanju.metrics.layoutMetrics(r.previewScope),r.metrics));
assert(isequal(gv.positions(3:4,:),geo.positions(3:4,:)) && gv.positions(1,2)>gv.positions(2,2));
again=simunanju.previewLayout(r.previewScope,args{:});assert(~again.accepted && isempty(again.file));clear view
repeat=simunanju.previewLayout(s,args{:});assert(repeat.accepted);v=load_system(repeat.file);view=onCleanup(@()close_system(v,0));
verify(repeat.previewScope,sem,gv,tree);clear view
verify(s,sem,geo,tree);assert(strcmp(get_param(h,'Dirty'),'off'));
ctx=simunanju.Context(s);st=ctx.undoStack();depth=st.depth();
% A manual edit after preview must not be overwritten by a stale plan.
old=get_param([s '/A'],'Position'); set_param([s '/A'],'Position',old+[0 10 0 10]);
[~,manual]=simunanju.layout.diagramSignature(s);why='';
try
    simunanju.applyLayoutInPlace(r,ctx);
catch err
    why=err.identifier;
end
assert(strcmp(why,'simunanju:apply:Unsaved') && st.depth()==depth);verify(s,sem,manual,tree);
clear owner
h=load_system(f);owner=onCleanup(@()close_system(h,0));
applyAndReplay(s,r,sem,geo,gv,tree,2);assert(strcmp(hash,Simulink.getFileChecksum(f)));
fprintf('PASS joint pair: pin order restored, interface and metadata fixed, stale edit refused.\n');
end

function checkFixed(s,folder)
h=new_system(s,'Model','ErrorIfShadowed'); owner=onCleanup(@()close_system(h,0));
add_block('built-in/Inport',[s '/In1'],'Position',[50 70 80 90]);
add_block('built-in/Inport',[s '/In2'],'Position',[50 230 80 250]);
% Offset the receiver rows: equal endpoint rows would put the two
% horizontal runs on top of each other rather than make a proper crossing.
add_block('built-in/Outport',[s '/Out1'],'Position',[430 100 460 120]);
add_block('built-in/Outport',[s '/Out2'],'Position',[430 200 460 220]);
connect(s,'In1/1','Out2/1',190);connect(s,'In2/1','Out1/1',290);
f=fullfile(folder,[s '.slx']);save_system(h,f);clear owner
h=load_system(f);owner=onCleanup(@()close_system(h,0));
[sem,geo,tree]=simunanju.layout.diagramSignature(s);
r=simunanju.previewLayout(s,'Strategies',"joint-terminals",'OpenPreview',false,'OutputDir',folder,'ForceReevaluate',true);
assert(r.baseline.numCrossings==1 && ~r.accepted && isempty(r.file)); verify(s,sem,geo,tree);
end

function checkTap(folder)
% A real two-line Scope caption cannot fit above its sibling. The old tap
% must be able to leave the SAME branch point on the free side instead.
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
old=path; restore=onCleanup(@()path(old)); addpath(demos,'-end');
[file,cleanup]=diagnosticCopy(fullfile(demos,'slrgex_f14.slx'),true);
h=load_system(file); owner=onCleanup(@()close_system(h,0));
args={'OutputDir',folder,'OpenPreview',false,'ForceReevaluate',true};
seed=simunanju.previewLayout(h,args{:});assert(seed.accepted && ~any(strcmp({seed.trials.strategy},'joint-terminals')));
clear owner
h=load_system(seed.file);owner=onCleanup(@()close_system(h,0));s=seed.previewScope;
[sem,geo,tree]=simunanju.layout.diagramSignature(s); base=simunanju.metrics.layoutMetrics(s);
r=simunanju.previewLayout(s,args{:},'Strategies',"joint-terminals");
if ~r.accepted
    % The stronger native default can already place the branch so the old
    % Scope tap conflict no longer exists. The pair fixture above still
    % exercises an accepted joint-terminal edit and its writeback/undo path.
    assert(isempty(r.file) && isequal(r.metrics,base));
    q=simunanju.metrics.layoutMetrics(s);
    assert(q.numBlockOverlaps==0 && q.numLinesCrossingBlocks==0 && ...
        q.numNonOrthogonalSegments==0);
    verify(s,sem,geo,tree);
    fprintf('PASS joint branch: default already removed the tap crossing; opt-in was a no-op.\n');
    return
end
assert(r.accepted && r.stability.verified && ~r.routingOnly,'%s',trialText(r));
assert(r.metrics.numCrossings<base.numCrossings && r.metrics.numBends<=base.numBends && ...
    r.metrics.totalTooSmallLineLineDistance<=base.totalTooSmallLineLineDistance && ...
    r.metrics.totalLineLength<=base.totalLineLength && r.metrics.layoutArea<=base.layoutArea);
v=load_system(r.file); view=onCleanup(@()close_system(v,0));
[~,goal]=simunanju.layout.diagramSignature(r.previewScope);
changed=find(any(geo.positions~=goal.positions,2));
assert(isscalar(changed) && strcmp(sem.blocks{changed}{2},'Scope'));
side=sem.blocks{changed}{1}; before=tap(s,side); after=tap(r.previewScope,side);
assert(isequal(before.trunk,after.trunk) && isequal(before.fixed,after.fixed));
assert(isequal(before.p(1,:),after.p(1,:)) && (before.p(2,2)-before.p(1,2))*(after.p(2,2)-after.p(1,2))<0);
clear view
applyAndReplay(s,r,sem,geo,goal,tree,1);
fprintf('PASS joint branch: %d -> %d crossings, trunk and sibling unchanged.\n',base.numCrossings,r.metrics.numCrossings);
end

function a=tap(s,name)
ph=get_param([s '/' name],'PortHandles'); wire=get_param(ph.Inport,'Line'); parent=get_param(wire,'LineParent');
children=get_param(parent,'LineChildren');sib=children(children~=wire & children>0);assert(isscalar(sib));
a.p=get_param(wire,'Points');a.trunk=get_param(parent,'Points');a.fixed=get_param(sib,'Points');
end

function applyAndReplay(s,r,sem,geo,goal,tree,n)
ctx=simunanju.Context(s); st=ctx.undoStack(); depth=st.depth(); hash=Simulink.getFileChecksum(r.source);
lines=@()sort(find_system(s,'SearchDepth',1,'FindAll','on','Type','line')); ids=lines();
ap=simunanju.applyLayoutInPlace(r,ctx);assert(ap.movedBlocks==n && ap.undo && st.depth()==depth+1);
verify(s,sem,goal,tree);st.undo();verify(s,sem,geo,tree);st.redo();verify(s,sem,goal,tree);
assert(isequal(ids,lines()) && strcmp(hash,Simulink.getFileChecksum(r.source)));
end

function l=connect(s,src,dst,x)
l=add_line(s,src,dst,'autorouting','off');p=get_param(l,'Points');
set_param(l,'Points',[p(1,:);x p(1,2);x p(end,2);p(end,:)]);
end
function verify(s,sem,geo,tree)
[a,b,c]=simunanju.layout.diagramSignature(s); assert(isequaln(a,sem) && isequaln(b,geo) && isequal(c,tree));
end
function s=trialText(r)
s=strjoin([{r.reason} {r.trials.reason}],'; ');
end
