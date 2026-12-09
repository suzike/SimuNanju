function test_remove_signal()
%TEST_REMOVE_SIGNAL R2023b regression for forward/backward signal removal.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_rs_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Gain',[mdl '/G'],'Position',[60 100 120 140]);
add_block('built-in/Outport',[mdl '/O1'],'Position',[300 80 330 94]);
add_block('built-in/Outport',[mdl '/O2'],'Position',[300 160 330 174]);
add_line(mdl,'G/1','O1/1'); add_line(mdl,'G/1','O2/1');
ctx=simunanju.Context(mdl,{get_param([mdl '/G'],'Handle')});
r=simunanju.ops.removeSignalForward(ctx,get_param([mdl '/G'],'Handle'));
assert(~connected([mdl '/O1'],'in'),'Forward removal left O1 connected.');
assert(~connected([mdl '/O2'],'in'),'Forward removal left O2 connected.');
assert(any(r.destinations==string([mdl '/O1'])),'Forward report missed O1.');
ctx.undoStack().undo();
assert(connected([mdl '/O1'],'in')&&connected([mdl '/O2'],'in'),'Undo did not restore both branches.');
ctx.undoStack().redo();
assert(~connected([mdl '/O1'],'in')&&~connected([mdl '/O2'],'in'),'Redo did not remove both branches.');
ctx.undoStack().undo();
% Backward: remove only O1's branch.
ctx2=simunanju.Context(mdl,{get_param([mdl '/O1'],'Handle')});
r2=simunanju.ops.removeSignalBackward(ctx2,get_param([mdl '/O1'],'Handle'));
assert(~connected([mdl '/O1'],'in'),'Backward removal left O1 connected.');
assert(connected([mdl '/O2'],'in'),'Backward removal removed the sibling branch O2.');
assert(r2.partial,'Backward removal should be marked partial.');
ctx2.undoStack().undo();
assert(connected([mdl '/O1'],'in'),'Undo did not restore O1.');
assert(connected([mdl '/O2'],'in'),'Undo disturbed O2.');
ctx2.undoStack().redo();
assert(~connected([mdl '/O1'],'in'),'Redo did not remove O1 again.');
assert(connected([mdl '/O2'],'in'),'Redo removed O2.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="removeSignalForward"),'RemoveSignalForward missing from registry.');
assert(any(ids=="removeSignalBackward"),'RemoveSignalBackward missing from registry.');
fprintf('test_remove_signal: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
