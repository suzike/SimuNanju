function test_remove_goto_from()
%TEST_REMOVE_GOTO_FROM R2023b regression for S5/S6 virtual-block cleanup.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_rg_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/I'],'Position',[20 100 50 114]);
add_block('built-in/Gain',[mdl '/A'],'Position',[100 95 150 119]);
add_block('built-in/Goto',[mdl '/G'],'Position',[220 100 260 130],'GotoTag','g');
add_block('built-in/From',[mdl '/F'],'Position',[320 100 360 130],'GotoTag','g');
add_block('built-in/Gain',[mdl '/B'],'Position',[420 95 470 119]);
add_block('built-in/Outport',[mdl '/O'],'Position',[540 100 570 114]);
add_line(mdl,'I/1','A/1'); add_line(mdl,'A/1','G/1');
add_line(mdl,'F/1','B/1'); add_line(mdl,'B/1','O/1');
ctx=simunanju.Context(mdl,{get_param([mdl '/A'],'Handle')});
r=simunanju.ops.removeSignalForward(ctx,get_param([mdl '/A'],'Handle'));
assert(getSimulinkBlockHandle([mdl '/G'])==-1,'Forward removal left the Goto.');
assert(getSimulinkBlockHandle([mdl '/F'])==-1,'Forward removal left the From.');
assert(~connected([mdl '/B'],'in'),'Forward removal left B connected.');
assert(any(r.removedVirtual==string([mdl '/G'])),'Forward report missed the Goto.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/G'])>0,'Undo did not restore the Goto.');
assert(getSimulinkBlockHandle([mdl '/F'])>0,'Undo did not restore the From.');
assert(connected([mdl '/A'],'out'),'Undo did not restore A -> Goto.');
assert(connected([mdl '/B'],'in'),'Undo did not restore From -> B.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/G'])==-1,'Redo left the Goto.');
ctx.undoStack().undo();
% Backward from B input.
ctx2=simunanju.Context(mdl,{get_param([mdl '/B'],'Handle')});
r2=simunanju.ops.removeSignalBackward(ctx2,get_param([mdl '/B'],'Handle'));
assert(getSimulinkBlockHandle([mdl '/F'])==-1,'Backward removal left the From.');
assert(getSimulinkBlockHandle([mdl '/G'])==-1,'Backward removal left the Goto.');
assert(~connected([mdl '/B'],'in'),'Backward removal left B connected.');
assert(any(r2.removedVirtual==string([mdl '/F'])),'Backward report missed the From.');
ctx2.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/F'])>0,'Backward undo did not restore the From.');
assert(getSimulinkBlockHandle([mdl '/G'])>0,'Backward undo did not restore the Goto.');
assert(connected([mdl '/B'],'in'),'Backward undo did not restore From -> B.');
fprintf('test_remove_goto_from: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
