function test_goto_chain()
%TEST_GOTO_CHAIN R2023b regression for chained Goto/From conversion.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_gc_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/I'],'Position',[20 100 50 114]);
add_block('built-in/Gain',[mdl '/A'],'Position',[100 95 150 119]);
add_block('built-in/Goto',[mdl '/G1'],'Position',[210 100 250 130],'GotoTag','g1');
add_block('built-in/From',[mdl '/F1'],'Position',[300 100 340 130],'GotoTag','g1');
add_block('built-in/Goto',[mdl '/G2'],'Position',[400 100 440 130],'GotoTag','g2');
add_block('built-in/From',[mdl '/F2'],'Position',[500 100 540 130],'GotoTag','g2');
add_block('built-in/Gain',[mdl '/B'],'Position',[600 95 650 119]);
add_block('built-in/Outport',[mdl '/O'],'Position',[720 100 750 114]);
add_line(mdl,'I/1','A/1'); add_line(mdl,'A/1','G1/1');
add_line(mdl,'F1/1','G2/1'); add_line(mdl,'F2/1','B/1');
add_line(mdl,'B/1','O/1');
ctx=simunanju.Context(mdl,{get_param([mdl '/G1'],'Handle'), ...
    get_param([mdl '/F1'],'Handle'),get_param([mdl '/G2'],'Handle'), ...
    get_param([mdl '/F2'],'Handle')});
r=simunanju.ops.convertGotoFroms(ctx,ctx.Selection);
assert(numel(find_system(mdl,'BlockType','Goto'))==0,'Goto remains after chain conversion.');
assert(numel(find_system(mdl,'BlockType','From'))==0,'From remains after chain conversion.');
assert(connected([mdl '/A'],'out'),'A is not connected after chain conversion.');
assert(connected([mdl '/B'],'in'),'B is not connected after chain conversion.');
assert(numel(r.convertedTags)==2,'Both tags should be reported.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/G1'])>0&&getSimulinkBlockHandle([mdl '/F1'])>0&& ...
    getSimulinkBlockHandle([mdl '/G2'])>0&&getSimulinkBlockHandle([mdl '/F2'])>0, ...
    'Undo did not restore the chain.');
assert(connected([mdl '/A'],'out'),'Undo did not restore A -> G1.');
assert(connected([mdl '/B'],'in'),'Undo did not restore F2 -> B.');
ctx.undoStack().redo();
assert(numel(find_system(mdl,'BlockType','Goto'))==0,'Redo left a Goto.');
assert(connected([mdl '/B'],'in'),'Redo lost B input.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="convertGotoFroms"),'ConvertGotoFroms missing from registry.');
fprintf('test_goto_chain: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
