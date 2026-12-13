function test_bus_element_remove()
%TEST_BUS_ELEMENT_REMOVE R2023b regression for S5/S6 Bus Selector elements.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_ber_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
for k=1:3
    add_block('built-in/Gain',sprintf('%s/G%d',mdl,k),'Position',[40 40+80*(k-1) 90 80+80*(k-1)]);
    add_block('built-in/Outport',sprintf('%s/O%d',mdl,k),'Position',[520 40+80*(k-1) 550 54+80*(k-1)]);
end
add_block('built-in/BusCreator',[mdl '/BC'],'Position',[170 60 210 220],'Inputs','3');
add_block('built-in/BusSelector',[mdl '/BS'],'Position',[290 70 330 210]);
add_line(mdl,'BC/1','BS/1');
for k=1:3
    add_line(mdl,sprintf('G%d/1',k),sprintf('BC/%d',k));
    l=lineRoot(get_param(get_param(sprintf('%s/G%d',mdl,k),'PortHandles').Outport(1),'Line'));
    set_param(l,'Name',char("e"+string(k)));
    add_line(mdl,sprintf('BS/%d',k),sprintf('O%d/1',k));
end
set_param([mdl '/BS'],'OutputSignals','e1,e2,e3');
[before,geo]=simunanju.layout.diagramSignature(mdl);
ctx=simunanju.Context(mdl,{get_param([mdl '/BS'],'Handle')});
r=simunanju.ops.removeSignalForward(ctx,get_param([mdl '/BS'],'Handle'), ...
    struct('Element',2));
assert(~connected([mdl '/O2'],'in'),'Forward bus removal left O2 connected.');
assert(connected([mdl '/O1'],'in')&&connected([mdl '/O3'],'in'),'Forward bus removal hit other elements.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="e1,e3",'OutputSignals was not shrunk.');
assert(r.removedElements=="e2",'Removed element was not reported.');
ctx.undoStack().undo();
assert(connected([mdl '/O2'],'in'),'Undo did not restore the bus element.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="e1,e2,e3",'Undo did not restore OutputSignals.');
[s1,g1]=simunanju.layout.diagramSignature(mdl);
assert(isequaln(before,s1) && isequaln(geo,g1),'Selector labels, wiring or pin identity drifted on undo.');
ctx.undoStack().redo();
assert(~connected([mdl '/O2'],'in'),'Redo did not remove the element again.');
ctx.undoStack().undo();
% Backward from a destination fed by one selector output.
l=get_param(get_param([mdl '/O3'],'PortHandles').Inport(1),'Line');
if l>0, delete_line(l); end
add_block('built-in/Gain',[mdl '/D'],'Position',[400 250 450 290]);
add_line(mdl,'BS/3','D/1');
ctx2=simunanju.Context(mdl,{get_param([mdl '/D'],'Handle')});
r2=simunanju.ops.removeSignalBackward(ctx2,get_param([mdl '/D'],'Handle'));
assert(~connected([mdl '/D'],'in'),'Backward bus removal left D connected.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="e1,e2",'Backward removal did not shrink OutputSignals.');
assert(any(r2.removedElements=="e3"),'Backward removal did not report the element.');
ctx2.undoStack().undo();
assert(connected([mdl '/D'],'in'),'Backward undo did not restore the connection.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="e1,e2,e3",'Backward undo did not restore OutputSignals.');
fprintf('test_bus_element_remove: all assertions passed\n');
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
