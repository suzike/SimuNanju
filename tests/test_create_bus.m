function test_create_bus()
%TEST_CREATE_BUS R2023b regression for Create Bus.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_cb_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Gain',[mdl '/G1'],'Position',[40 40 90 80]);
add_block('built-in/Gain',[mdl '/G2'],'Position',[40 140 90 180]);
add_block('built-in/Outport',[mdl '/O1'],'Position',[400 40 430 54]);
add_block('built-in/Outport',[mdl '/O2'],'Position',[400 140 430 154]);
add_line(mdl,'G1/1','O1/1'); add_line(mdl,'G2/1','O2/1');
r1=lineRoot(get_param(get_param([mdl '/G1'],'PortHandles').Outport(1),'Line'));
r2=lineRoot(get_param(get_param([mdl '/G2'],'PortHandles').Outport(1),'Line'));
set_param(r1,'Name','alpha'); set_param(r2,'Name','beta');
ctx=simunanju.Context(mdl,{get_param([mdl '/G1'],'Handle'),get_param([mdl '/G2'],'Handle')});
rep=simunanju.ops.createBusFromSignals(ctx,ctx.Selection,struct('Name',"MyBus"));
assert(rep.creator==string([mdl '/MyBus_Creator']),'Reported creator path is wrong.');
assert(getSimulinkBlockHandle([mdl '/MyBus_Creator'])>0,'Bus Creator missing.');
assert(getSimulinkBlockHandle([mdl '/MyBus_Selector'])>0,'Bus Selector missing.');
assert(get_param([mdl '/MyBus_Creator'],'Inputs')=="2",'Bus Creator input count is wrong.');
out=get_param([mdl '/MyBus_Selector'],'OutputSignals');
assert(contains(out,'alpha')&&contains(out,'beta'),'Bus Selector outputs are wrong.');
assert(sourceBlock([mdl '/O1'])==string([mdl '/MyBus_Selector']),'O1 is not fed by the selector.');
assert(sourceBlock([mdl '/O2'])==string([mdl '/MyBus_Selector']),'O2 is not fed by the selector.');
assert(connected([mdl '/G1'],'out')&&connected([mdl '/G2'],'out'),'Sources are not connected to the bus.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/MyBus_Creator'])==-1,'Undo left the Bus Creator.');
assert(getSimulinkBlockHandle([mdl '/MyBus_Selector'])==-1,'Undo left the Bus Selector.');
assert(sourceBlock([mdl '/O1'])==string([mdl '/G1']),'Undo did not restore O1.');
assert(sourceBlock([mdl '/O2'])==string([mdl '/G2']),'Undo did not restore O2.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/MyBus_Creator'])>0,'Redo did not recreate the bus.');
assert(sourceBlock([mdl '/O1'])==string([mdl '/MyBus_Selector']),'Redo did not reroute O1.');
ctx.undoStack().undo();
% Unconnected source is still a bus element.
add_block('built-in/Gain',[mdl '/G3'],'Position',[40 240 90 280]);
ctx2=simunanju.Context(mdl,{get_param([mdl '/G1'],'Handle'), ...
    get_param([mdl '/G2'],'Handle'),get_param([mdl '/G3'],'Handle')});
rep2=simunanju.ops.createBusFromSignals(ctx2,ctx2.Selection,struct('Name',"MyBus"));
assert(get_param([mdl '/MyBus_Creator'],'Inputs')=="3",'Unconnected source was not included.');
assert(connected([mdl '/G3'],'out'),'Unconnected source was not connected to the bus.');
assert(any(rep2.elements=="G3"),'G3 is not reported as a bus element.');
ctx2.undoStack().undo();
assert(~connected([mdl '/G3'],'out'),'Undo left G3 connected.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="createBus"),'CreateBus is missing from the registry.');
fprintf('test_create_bus: all assertions passed\n');
end

function b=sourceBlock(blockPath)
p=get_param(blockPath,'PortHandles'); l=get_param(p.Inport(1),'Line');
b=""; if l<=0, return; end
r=lineRoot(l); sp=get_param(r,'SrcPortHandle');
if isscalar(sp)&&sp>0, b=string(get_param(sp,'Parent')); end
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
