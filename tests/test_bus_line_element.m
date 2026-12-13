function test_bus_line_element()
%TEST_BUS_LINE_ELEMENT R2023b regression for removing a bus element via line selection.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_ble_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
for k=1:3
    add_block('built-in/Gain',sprintf('%s/G%d',mdl,k),'Position',[40 40+80*(k-1) 90 80+80*(k-1)]);
    add_block('built-in/Outport',sprintf('%s/O%d',mdl,k),'Position',[520 40+80*(k-1) 550 54+80*(k-1)]);
end
add_block('built-in/BusCreator',[mdl '/BC'],'Position',[170 60 210 220],'Inputs','3');
add_block('built-in/BusSelector',[mdl '/BS'],'Position',[290 70 330 210], ...
    'OutputSignals','e1,e2,e3');
add_line(mdl,'BC/1','BS/1');
for k=1:3
    add_line(mdl,sprintf('G%d/1',k),sprintf('BC/%d',k));
    l=lineRoot(get_param(get_param(sprintf('%s/G%d',mdl,k),'PortHandles').Outport(1),'Line'));
    set_param(l,'Name',char("e"+string(k)));
    add_line(mdl,sprintf('BS/%d',k),sprintf('O%d/1',k));
end
% A separate, live bus with the same leaf name must not be edited.
add_block('built-in/BusCreator',[mdl '/OtherBus'],'Inputs','2','Position',[170 330 210 410]);
add_block('built-in/BusSelector',[mdl '/OtherSel'],'OutputSignals','e2,other','Position',[290 330 330 410]);
for j=1:2
    src=sprintf('X%d',j); dst=sprintf('Z%d',j); y=310+70*j;
    add_block('built-in/Constant',[mdl '/' src],'Position',[40 y 80 y+20]);
    add_block('built-in/Terminator',[mdl '/' dst],'Position',[520 y 540 y+20]);
    names={'e2','other'};
    set_param(add_line(mdl,[src '/1'],sprintf('OtherBus/%d',j)),'Name',names{j});
    add_line(mdl,sprintf('OtherSel/%d',j),[dst '/1']);
end
add_line(mdl,'OtherBus/1','OtherSel/1');
% Select the bus line between BC and BS.
busLine=get_param(get_param([mdl '/BC'],'PortHandles').Outport(1),'Line');
ctx=simunanju.Context(mdl,{});
ctx.SelectedLines=busLine;
% Refuse BEFORE editing: the same input or selector output also feeds a bystander.
add_block('built-in/Terminator',[mdl '/Tap'],'Position',[550 245 570 265]);
for c={'G2/1','BS/2'}
    add_line(mdl,c{1},'Tap/1','autorouting','on');
    if strcmp(c{1},'G2/1'), id='SharedInput'; else, id='SharedOutput'; end
    mustRefuse(ctx,busLine,"e2",id);
    delete_line(mdl,c{1},'Tap/1');
end
mustRefuse(ctx,busLine,"bus.e2",'NestedBus');
rename=get_param(get_param([mdl '/G1'],'PortHandles').Outport,'Line');
set_param(rename,'Name','e2'); mustRefuse(ctx,busLine,"e2",'AmbiguousElement');
set_param(rename,'Name','e1');
% Preserve both line metadata and logging on the survivor that changes index.
ph=get_param([mdl '/BS'],'PortHandles');
set_param(ph.Outport(3),'DataLogging','on','TestPoint','on');
set_param(get_param(ph.Outport(3),'Line'),'Tag','keep3','Description','third output');
g3=get_param([mdl '/G3'],'PortHandles');
set_param(get_param(g3.Outport,'Line'),'Tag','source3');
set_param(g3.Outport,'MustResolveToSignalObject','on');
original=simunanju.layout.diagramSignature(mdl);
r=simunanju.ops.removeBusElement(ctx,busLine,"e2");
assert(strcmp(get_param([mdl '/OtherSel'],'OutputSignals'),'e2,other') && connected([mdl '/Z1'],'in'), ...
    'Deleting e2 on BC mutated the unrelated e2 selector.');
assert(r.element=="e2" && r.updatedSelectors==1,'Wrong element/selector count reported.');
assert(~connected([mdl '/O2'],'in'),'O2 still connected after element removal.');
assert(connected([mdl '/O1'],'in')&&connected([mdl '/O3'],'in'),'Other elements affected.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="e1,e3",'Selector not updated.');
assert(get_param([mdl '/BC'],'Inputs')=="2",'Creator not shrunk.');
assertKeptPorts(mdl);
% The old consumer is free after removal. Undo must never replace a new wire.
add_line(mdl,'G2/1','O2/1','autorouting','on');
st=ctx.undoStack(); depth=st.depth(); failure='';
try
    st.undo();
catch ME
    failure=ME.identifier;
end
assert(strcmp(failure,'simunanju:bus:ChangedBus') && st.depth()==depth && connected([mdl '/O2'],'in'));
delete_line(mdl,'G2/1','O2/1');
st.undo();
assert(isequaln(original,simunanju.layout.diagramSignature(mdl)),'Undo changed the original bus semantics.');
assert(connected([mdl '/O2'],'in'),'Undo did not restore O2.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="e1,e2,e3",'Undo did not restore selector.');
assert(get_param([mdl '/BC'],'Inputs')=="3",'Undo did not restore creator.');
ctx.undoStack().redo();
assert(~connected([mdl '/O2'],'in'),'Redo did not remove element again.');
assertKeptPorts(mdl);
st.undo();
% Last element: the reindexed suffix becomes empty, including on replay.
simunanju.ops.removeBusElement(ctx,busLine,"e3");
assert(~connected([mdl '/O3'],'in') && connected([mdl '/O2'],'in'));
st.undo(); assert(isequaln(original,simunanju.layout.diagramSignature(mdl)));
st.redo(); assert(~connected([mdl '/O3'],'in'));
st.undo();
fprintf('test_bus_line_element: all assertions passed\n');
end

function assertKeptPorts(mdl)
% Connectivity alone cannot tell us whether shrinking a block lost G3 -> BC.
bc=get_param([mdl '/BC'],'PortHandles'); bs=get_param([mdl '/BS'],'PortHandles');
source=get_param([mdl '/G3'],'PortHandles');
assert(strcmp(get_param(get_param(source.Outport,'Line'),'Tag'),'source3') && ...
    strcmp(get_param(source.Outport,'MustResolveToSignalObject'),'on'));
l3=get_param(bs.Outport(2),'Line');
assert(strcmp(get_param(l3,'Tag'),'keep3') && strcmp(get_param(l3,'Description'),'third output'));
assert(strcmp(get_param(bs.Outport(2),'DataLogging'),'on') && strcmp(get_param(bs.Outport(2),'TestPoint'),'on'));
for i=1:2
    k=2*i-1; l=get_param(bc.Inport(i),'Line');
    assert(l>0 && strcmp(get_param(lineRoot(l),'Name'),sprintf('e%d',k)), ...
        'Creator input %d lost element e%d.',i,k);
    out=get_param(sprintf('%s/O%d',mdl,k),'PortHandles');
    assert(get_param(lineRoot(get_param(out.Inport,'Line')),'SrcPortHandle')==bs.Outport(i), ...
        'Selector output %d no longer drives O%d.',i,k);
end
end

function mustRefuse(ctx,line,element,id)
[s,g]=simunanju.layout.diagramSignature(ctx.SystemPath); st=ctx.undoStack();
depth=st.depth(); redo=st.canRedo(); actual='';
try
    simunanju.ops.removeBusElement(ctx,line,element);
catch ME
    actual=ME.identifier;
end
assert(strcmp(actual,['simunanju:bus:' id]),'Expected %s; got %s',id,actual);
[a,b]=simunanju.layout.diagramSignature(ctx.SystemPath);
assert(isequaln(s,a)&&isequaln(g,b)&&depth==st.depth()&&redo==st.canRedo());
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
