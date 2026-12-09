function test_create_subsystem()
%TEST_CREATE_SUBSYSTEM R2023b regression for wrapping blocks into a subsystem.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_cs_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/I'],'Position',[20 100 50 114]);
add_block('built-in/Gain',[mdl '/G'],'Position',[120 95 180 135]);
add_block('built-in/Gain',[mdl '/G2'],'Position',[240 95 300 135]);
add_block('built-in/Outport',[mdl '/O'],'Position',[400 100 430 114]);
add_line(mdl,'I/1','G/1'); add_line(mdl,'G/1','G2/1'); add_line(mdl,'G2/1','O/1');
pG=get_param([mdl '/G'],'Position'); pG2=get_param([mdl '/G2'],'Position');
sel={get_param([mdl '/G'],'Handle'),get_param([mdl '/G2'],'Handle')};
ctx=simunanju.Context(mdl,sel);
r=simunanju.ops.createSubsystemFromBlocks(ctx,sel,struct('Name',"SubX"));
assert(r.created==string([mdl '/SubX']),'Reported subsystem path is wrong.');
assert(getSimulinkBlockHandle([mdl '/SubX'])>0,'Subsystem was not created.');
assert(getSimulinkBlockHandle([mdl '/SubX/G'])>0,'G was not moved inside.');
assert(getSimulinkBlockHandle([mdl '/SubX/G2'])>0,'G2 was not moved inside.');
assert(connected([mdl '/I'],'out'),'External source port is not connected.');
assert(connected([mdl '/O'],'in'),'External destination port is not connected.');
assert(getSimulinkBlockHandle([mdl '/SubX/I'])>0,'Subsystem input port was not named I.');
assert(getSimulinkBlockHandle([mdl '/SubX/O'])>0,'Subsystem output port was not named O.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/SubX'])==-1,'Undo left the subsystem.');
assert(isequal(get_param([mdl '/G'],'Position'),pG),'Undo did not restore G position.');
assert(isequal(get_param([mdl '/G2'],'Position'),pG2),'Undo did not restore G2 position.');
assert(connected([mdl '/G'],'in'),'Undo did not restore I -> G.');
assert(connected([mdl '/G2'],'in'),'Undo did not restore G -> G2.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/SubX'])>0,'Redo did not recreate the subsystem.');
assert(getSimulinkBlockHandle([mdl '/SubX/I'])>0,'Redo lost the input port name.');
assert(getSimulinkBlockHandle([mdl '/SubX/O'])>0,'Redo lost the output port name.');
ctx.undoStack().undo();
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="createSubsystem"),'CreateSubsystem is missing from the registry.');
fprintf('test_create_subsystem: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
