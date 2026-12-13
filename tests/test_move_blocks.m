function test_move_blocks()
%TEST_MOVE_BLOCKS R2023b regression for moving self-contained block groups.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_mv_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Gain',[mdl '/U'],'Position',[20 20 70 60]);
add_block('built-in/SubSystem',[mdl '/S'],'Position',[200 100 350 220]);
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Gain',[mdl '/S/A'],'Position',[30 30 80 70]);
add_block('built-in/Gain',[mdl '/S/B'],'Position',[130 30 180 70]);
add_line([mdl '/S'],'A/1','B/1');
ctx=simunanju.Context([mdl '/S'],{get_param([mdl '/S/A'],'Handle'),get_param([mdl '/S/B'],'Handle')});
r=simunanju.ops.moveBlocksUp(ctx,ctx.Selection);
assert(getSimulinkBlockHandle([mdl '/A'])>0,'A did not move up.');
assert(getSimulinkBlockHandle([mdl '/B'])>0,'B did not move up.');
assert(getSimulinkBlockHandle([mdl '/S/A'])==-1,'A still exists inside S.');
assert(connected([mdl '/A'],'out'),'A -> B line was lost.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/A'])>0,'Undo did not restore A inside S.');
assert(getSimulinkBlockHandle([mdl '/S/B'])>0,'Undo did not restore B inside S.');
assert(connected([mdl '/S/A'],'out'),'Undo lost the internal line.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/A'])>0,'Redo did not move A up again.');
ctx.undoStack().undo();
% Down: top A/B into empty child subsystem T.
add_block('built-in/SubSystem',[mdl '/T'],'Position',[400 300 520 400]);
add_block('built-in/Gain',[mdl '/X'],'Position',[500 100 550 140]);
add_block('built-in/Gain',[mdl '/Y'],'Position',[600 100 650 140]);
add_line(mdl,'X/1','Y/1');
ctx2=simunanju.Context(mdl,{get_param([mdl '/X'],'Handle'),get_param([mdl '/Y'],'Handle')});
r2=simunanju.ops.moveBlocksDown(ctx2,ctx2.Selection,struct('Target',[mdl '/T']));
assert(getSimulinkBlockHandle([mdl '/T/X'])>0,'X did not move down.');
assert(getSimulinkBlockHandle([mdl '/T/Y'])>0,'Y did not move down.');
assert(connected([mdl '/T/X'],'out'),'X -> Y line was lost when moving down.');
ctx2.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/X'])>0,'Undo did not restore X at top.');
assert(connected([mdl '/X'],'out'),'Undo lost X -> Y at top.');
ctx2.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/T/X'])>0,'Redo did not move X down again.');
% Boundary-connected group: external signal and an unselected internal sink.
add_block('built-in/Inport',[mdl '/Iext'],'Position',[20 500 50 514]);
add_block('built-in/Inport',[mdl '/S/Iin'],'Position',[20 500 50 514]);
add_line([mdl '/S'],'Iin/1','A/1'); add_line(mdl,'Iext/1','S/1');
ctx3=simunanju.Context([mdl '/S'],{get_param([mdl '/S/A'],'Handle')});
simunanju.ops.moveBlocksUp(ctx3,ctx3.Selection);
assert(getSimulinkBlockHandle([mdl '/A'])>0,'Boundary-connected A did not move up.');
assert(connected([mdl '/A'],'in'),'A lost its external input after the move.');
assert(connected([mdl '/S/B'],'in'),'B lost its input after A moved up.');
ctx3.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/A'])>0,'Undo did not restore boundary-connected A.');
assert(connected([mdl '/S/A'],'in'),'Undo did not restore Iin -> A.');
assert(connected([mdl '/S/B'],'in'),'Undo did not restore A -> B.');
% Move the Inport block itself.
ctx4=simunanju.Context([mdl '/S'],{get_param([mdl '/S/Iin'],'Handle')});
simunanju.ops.moveBlocksUp(ctx4,ctx4.Selection);
assert(getSimulinkBlockHandle([mdl '/Iin'])>0,'Selected Inport did not move up.');
assert(~connected([mdl '/Iext'],'out'),'Parent external line was not detached.');
assert(connected([mdl '/S/A'],'in'),'A lost input after moving the Inport.');
ctx4.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/Iin'])>0,'Undo did not restore the Inport in S.');
assert(connected([mdl '/Iext'],'out'),'Undo did not restore the external parent line.');
assert(connected([mdl '/S/A'],'in'),'Undo did not restore Iin -> A.');
ctx4.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/Iin'])>0,'Redo did not move the Inport up.');
ctx4.undoStack().undo();
% Move an Outport block itself.
add_block('built-in/Outport',[mdl '/S/Oso'],'Position',[260 60 290 74]);
add_line([mdl '/S'],'B/1','Oso/1');
add_block('built-in/Outport',[mdl '/Oext'],'Position',[500 100 530 114]);
add_line(mdl,'S/1','Oext/1');
ctx5=simunanju.Context([mdl '/S'],{get_param([mdl '/S/Oso'],'Handle')});
simunanju.ops.moveBlocksUp(ctx5,ctx5.Selection);
assert(getSimulinkBlockHandle([mdl '/Oso'])>0,'Selected Outport did not move up.');
assert(~connected([mdl '/Oext'],'in'),'External output line was not detached.');
assert(connected([mdl '/S/B'],'out'),'B lost its output after moving the Outport.');
ctx5.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/Oso'])>0,'Undo did not restore the Outport in S.');
assert(connected([mdl '/Oext'],'in'),'Undo did not restore S -> Oext.');
assert(connected([mdl '/S/Oso'],'in'),'Undo did not restore B -> Oso.');
% Mixed port/non-port selection: both move together.
ctx6=simunanju.Context([mdl '/S'],{get_param([mdl '/S/Iin'],'Handle'), ...
    get_param([mdl '/S/A'],'Handle')});
simunanju.ops.moveBlocksUp(ctx6,ctx6.Selection);
assert(getSimulinkBlockHandle([mdl '/Iin'])>0,'Mixed move: Inport did not move up.');
assert(getSimulinkBlockHandle([mdl '/A'])>0,'Mixed move: Gain did not move up.');
assert(connected([mdl '/A'],'in'),'Mixed move: A lost input from moved Inport.');
ctx6.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/Iin'])>0,'Mixed undo: Inport not restored.');
assert(getSimulinkBlockHandle([mdl '/S/A'])>0,'Mixed undo: Gain not restored.');
assert(connected([mdl '/S/A'],'in'),'Mixed undo: Iin -> A not restored.');
ctx6.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/Iin'])>0 && connected([mdl '/A'],'in'),'Mixed redo lost Iin -> A.');
ctx6.undoStack().undo();
assert(connected([mdl '/S/A'],'in') && connected([mdl '/Iext'],'out'),'Second mixed undo lost an endpoint.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(all(ismember(["moveBlocksUp","moveBlocksDown","splitSubsystem"],ids)), ...
    'Partition actions are missing from the registry.');
fprintf('test_move_blocks: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
