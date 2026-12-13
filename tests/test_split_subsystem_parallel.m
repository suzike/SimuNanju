function test_split_subsystem_parallel()
%TEST_SPLIT_SUBSYSTEM_PARALLEL R2023b regression for a parent-level split.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_p5_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/SubSystem',[mdl '/S'],'Position',[200 100 360 240]);
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',[mdl '/S/si'],'Position',[20 60 50 74]);
add_block('built-in/Gain',[mdl '/S/A'],'Position',[90 55 140 79]);
add_block('built-in/Gain',[mdl '/S/B'],'Position',[190 55 240 79]);
add_block('built-in/Outport',[mdl '/S/so'],'Position',[300 60 330 74]);
add_line([mdl '/S'],'si/1','A/1'); add_line([mdl '/S'],'A/1','B/1'); add_line([mdl '/S'],'B/1','so/1');
add_block('built-in/Inport',[mdl '/I'],'Position',[20 150 50 164]);
add_block('built-in/Outport',[mdl '/O'],'Position',[480 150 510 164]);
add_line(mdl,'I/1','S/1'); add_line(mdl,'S/1','O/1');
ctx=simunanju.Context([mdl '/S'],{get_param([mdl '/S/A'],'Handle'), ...
    get_param([mdl '/S/B'],'Handle')});
r=simunanju.ops.splitSubsystemParallel(ctx,ctx.Selection,struct('Name',"P5"));
assert(getSimulinkBlockHandle([mdl '/P5'])>0,'Parallel subsystem was not created beside S.');
assert(getSimulinkBlockHandle([mdl '/P5/A'])>0&&getSimulinkBlockHandle([mdl '/P5/B'])>0, ...
    'A/B were not moved into the parallel subsystem.');
assert(getSimulinkBlockHandle([mdl '/S/A'])==-1,'A still remains inside S.');
assert(connected([mdl '/P5/A'],'out'),'Internal A -> B line was lost.');
assert(connected([mdl '/P5'],'in'),'Parallel subsystem input is not connected.');
assert(connected([mdl '/P5'],'out'),'Parallel subsystem output is not connected.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/P5'])==-1,'Undo left the parallel subsystem.');
assert(getSimulinkBlockHandle([mdl '/S/A'])>0&&getSimulinkBlockHandle([mdl '/S/B'])>0, ...
    'Undo did not restore A/B inside S.');
assert(connected([mdl '/S/A'],'out'),'Undo lost the internal A -> B line.');
assert(connected([mdl '/S/A'],'in'),'Undo did not restore si -> A.');
assert(connected([mdl '/S/B'],'out'),'Undo did not restore B -> so.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/P5'])>0,'Redo did not recreate the parallel subsystem.');
assert(getSimulinkBlockHandle([mdl '/P5/A'])>0,'Redo did not move A.');
ctx.undoStack().undo();
% Native expandSubsystem inserts a dangling stub for an originally free input.
add_block('built-in/Gain',[mdl '/S/Free'],'Position',[90 155 140 179]);
add_block('built-in/Terminator',[mdl '/S/Tap'],'Position',[260 155 280 175]);
add_line([mdl '/S'],'Free/1','Tap/1');
[sem,geo]=simunanju.layout.diagramSignature([mdl '/S']);
simunanju.ops.splitSubsystemParallel(ctx,{[mdl '/S/Free']},struct('Name',"P5"));
ctx.undoStack().undo();[s,g]=simunanju.layout.diagramSignature([mdl '/S']);
assert(isequaln(sem,s) && isequaln(geo,g),'Undo failed to restore a free pin or its adjacent wiring.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="splitSubsystem"),'SplitSubsystem missing from registry.');
fprintf('test_split_subsystem_parallel: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
