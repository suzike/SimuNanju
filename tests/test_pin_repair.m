function test_pin_repair()
%TEST_PIN_REPAIR Real R2023b menu edit for a deliberately displaced From tag.
% The saved source is clean. The only damage is a hand drag inside an already
% arranged subsystem; neither the parent nor any neighbouring lane may move.
assert(strcmp(version('-release'),'2023b'));
folder=tempname;mkdir(folder);files=onCleanup(@()rmdir(folder,'s')); %#ok<NASGU>
for n=[1 2 5 0]
    for mode=["autoLayout","refineLayout","completeLayout"]
        runCase(folder,n,mode);
    end
end
checkShortJog(folder);
fprintf('PASS pin repair: dirty nested From/Switch, 12 selection/action cases, short jog, exact undo/redo.\n');
end

function runCase(folder,n,mode)
[~,tag]=fileparts(tempname);m=['snj_pin_' tag(end-11:end)];
h=new_system(m,'Model','ErrorIfShadowed');owner=onCleanup(@()closeOwned(h,m)); %#ok<NASGU>
s=[m '/Logic'];add_block('built-in/SubSystem',s,'Position',[150 70 260 160]);
add_block('built-in/Inport',[s '/Input'],'Position',[40 53 70 67]);
add_block('built-in/Goto',[s '/Tag'],'GotoTag','raw','Position',[130 45 180 75]);add_line(s,'Input/1','Tag/1');
for i=1:8
    y=200+(i-1)*210;key=num2str(i);sw=add_block('built-in/Switch',[s '/Switch' key],'Position',[370 y-65 420 y+65]);p=get_param(sw,'PortHandles');
    for j=1:3
        a=get_param(p.Inport(j),'Position');py=a(2);
        if j==1,b=add_block('built-in/From',[s '/From' key],'GotoTag','raw','ShowName','off','Position',[230 py-12 270 py+12]);
        else,b=add_block('built-in/Constant',sprintf('%s/C%d_%d',s,i,j),'ShowName','off','Position',[235 py-12 265 py+12]);end
        ph=get_param(b,'PortHandles');add_line(s,ph.Outport,p.Inport(j),'autorouting','on');
    end
    b=add_block('built-in/Terminator',[s '/End' key],'ShowName','off','Position',[560 y-10 580 y+10]);ph=get_param(b,'PortHandles');add_line(s,p.Outport,ph.Inport,'autorouting','on');
end
add_block('built-in/Constant',[m '/U'],'Position',[50 95 80 125]);add_line(m,'U/1','Logic/1');
file=fullfile(folder,[m '.slx']);save_system(h,file,'SaveDirtyReferencedModels','off');
q=simunanju.metrics.layoutMetrics(s);assert(q.numBlockOverlaps==0 && q.numLinesCrossingBlocks==0);
from=[s '/From4']; sw=[s '/Switch4']; p=get_param(sw,'Position');a=get_param(from,'Position');
xy=[p(1)+5 p(2)+53];set_param(from,'Position',[xy xy+a(3:4)-a(1:2)]);
assert(strcmp(get_param(m,'Dirty'),'on'));
base=simunanju.metrics.layoutMetrics(s);assert(base.numBlockOverlaps==1 && base.numLinesCrossingBlocks>0);
[sem0,geo0,tree0]=simunanju.layout.diagramSignature(s);[parent0,parentGeo]=simunanju.layout.diagramSignature(m);
sel={from,sw,[s '/C4_2'],[s '/C4_3'],[s '/End4']};
for k=1:n,set_param(sel{k},'Selected','on');end
ctx=simunanju.Context(s,sel(1:n));st=ctx.undoStack();reg=simunanju.undo.ActionStack.registry();history=onCleanup(@()remove(reg,s)); %#ok<NASGU>
list=simunanju.actions.registry();ids=arrayfun(@(x)string(x.id()),list);idx=find(ids==mode);act=list(idx);
assert(act.isEnabled(ctx),'Action disabled in nested From/Switch case.');
act.run(ctx);
[sem1,geo1,tree1]=simunanju.layout.diagramSignature(s);q=simunanju.metrics.layoutMetrics(s);
assert(isequaln(sem0,sem1)&&isequal(tree0,tree1),'Signal metadata or branch ownership changed.');
assert(q.numBlockOverlaps==0 && q.numLinesCrossingBlocks==0 && q.numNonOrthogonalSegments==0 && q.numBends==0, ...
    'Case %s/%d failed to clear the deliberately introduced defect.',mode,n);
assert(st.depth()==1 && ~isequaln(geo0,geo1),'No effective undoable edit.');
assert(isequal(get_param(sw,'Position'),p),'The fixed Switch moved instead of its From.');
if n>0
    names=extractAfter(string(sel(1:n)),strlength(s)+1);
    [~,view]=simunanju.layout.selectionGuard(s,names);unselected=~view.selected;
    assert(isequal(geo0.positions(unselected,:),geo1.positions(unselected,:)),'An outside block moved.');
end
[ps,pg]=simunanju.layout.diagramSignature(m);assert(isequaln(parent0,ps)&&isequaln(parentGeo,pg),'Parent diagram changed.');
st.undo();[su,gu,tu]=simunanju.layout.diagramSignature(s);assert(isequaln(sem0,su)&&isequaln(geo0,gu)&&isequal(tree0,tu),'Undo did not restore the dirty input.');
st.redo();[sr,gr,tr]=simunanju.layout.diagramSignature(s);assert(isequaln(sem1,sr)&&isequaln(geo1,gr)&&isequal(tree1,tr),'Redo changed the routed result.');
st.undo();assert(st.depth()==0 && strcmp(get_param(m,'Dirty'),'on'));fprintf('PASS %s, selection=%d, 1 overlap/1 through -> 0, 1 bend -> 0.\n',mode,n);
end

function checkShortJog(folder)
[~,tag]=fileparts(tempname);m=['snj_jog_' tag(end-11:end)];h=new_system(m,'Model','ErrorIfShadowed');owner=onCleanup(@()closeOwned(h,m)); %#ok<NASGU>
add_block('built-in/Constant',[m '/A'],'Position',[40 65 80 95]);add_block('built-in/Gain',[m '/B'],'Position',[260 65 300 95]);
l=add_line(m,'A/1','B/1');p=get_param(l,'Points');y=p(1,2);set_param(l,'Points',[p(1,:);125 y;125 y+5;180 y+5;180 y;p(end,:)]);
[sem,geo]=simunanju.layout.diagramSignature(m);q0=simunanju.metrics.layoutMetrics(m);assert(q0.numBends==4);
save_system(h,fullfile(folder,[m '.slx']));
r=simunanju.previewLayout(m,'Mode','refine','OpenPreview',false,'OutputDir',folder,'ForceReevaluate',true);
assert(r.accepted && r.metrics.numBends==0,'A free five-pixel dogleg survived refinement.');
ctx=simunanju.Context(m);st=ctx.undoStack();reg=simunanju.undo.ActionStack.registry();history=onCleanup(@()remove(reg,m)); %#ok<NASGU>
a=simunanju.applyLayoutInPlace(r,ctx);assert(a.undo);assert(isequaln(sem,simunanju.layout.diagramSignature(m)));
p=get_param(l,'Points');assert(all(p(:,2)==p(1,2)) && all(diff(p(:,1))>=0),'The actual wire is not straight.');
st.undo();[~,g]=simunanju.layout.diagramSignature(m);assert(isequaln(geo,g));
st.redo();q1=simunanju.metrics.layoutMetrics(m);assert(q1.numBends==0);
fprintf('PASS short same-row dogleg: 4 -> 0 bends, no semantic change.\n');
end

function closeOwned(h,name)
if ishandle(h) && strcmp(getfullname(h),name),close_system(h,0);end
end
