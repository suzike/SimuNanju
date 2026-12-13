function test_move_ports()
%TEST_MOVE_PORTS R2023b regression for moving port blocks down into a subsystem.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_mp_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/I'],'Position',[40 100 70 114]);
add_block('built-in/Outport',[mdl '/O'],'Position',[220 100 250 114]);
add_line(mdl,'I/1','O/1');
add_block('built-in/SubSystem',[mdl '/T'],'Position',[330 80 460 180]);
lines=find_system([mdl '/T'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/T/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
ctx=simunanju.Context(mdl,{get_param([mdl '/I'],'Handle'),get_param([mdl '/O'],'Handle')});
r=simunanju.ops.moveBlocksDown(ctx,ctx.Selection,struct('Target',[mdl '/T']));
assert(getSimulinkBlockHandle([mdl '/T/I'])>0&&getSimulinkBlockHandle([mdl '/T/O'])>0, ...
    'Port blocks did not move into T.');
assert(getSimulinkBlockHandle([mdl '/I'])==-1&&getSimulinkBlockHandle([mdl '/O'])==-1, ...
    'Port blocks remain at top level.');
assert(connected([mdl '/T/I'],'out'),'Internal I -> O line was lost.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/I'])>0&&getSimulinkBlockHandle([mdl '/O'])>0, ...
    'Undo did not restore the top-level ports.');
assert(connected([mdl '/I'],'out') && connected([mdl '/O'],'in'),'Undo lost the top-level I -> O signal.');
assert(connected([mdl '/I'],'out'),'Undo did not restore I -> O.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/T/I'])>0,'Redo did not move the ports down.');
ctx.undoStack().undo();
fprintf('test_move_ports: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
