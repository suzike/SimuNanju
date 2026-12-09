function test_goto_cross_system()
%TEST_GOTO_CROSS_SYSTEM R2023b regression for cross-subsystem Goto/From conversion.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_gx_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/SubSystem',[mdl '/S1'],'Position',[100 100 260 200]);
add_block('built-in/SubSystem',[mdl '/S2'],'Position',[350 100 510 200]);
for s={'S1','S2'}
    b=[mdl '/' s{1}];
    lines=find_system(b,'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
    for p={'In1','Out1'}
        q=[b '/' p{1}]; if getSimulinkBlockHandle(q)>0, delete_block(q); end
    end
end
add_block('built-in/Gain',[mdl '/S1/A'],'Position',[40 60 90 100]);
add_block('built-in/Goto',[mdl '/S1/G'],'Position',[150 60 190 90], ...
    'GotoTag','gx','TagVisibility','global');
add_line([mdl '/S1'],'A/1','G/1');
add_block('built-in/From',[mdl '/S2/F'],'Position',[40 60 80 90], ...
    'GotoTag','gx');
add_block('built-in/Gain',[mdl '/S2/B'],'Position',[150 60 200 100]);
add_line([mdl '/S2'],'F/1','B/1');
ctx=simunanju.Context(mdl,{get_param([mdl '/S1/G'],'Handle'),get_param([mdl '/S2/F'],'Handle')});
r=simunanju.ops.convertGotoFroms(ctx,ctx.Selection);
assert(getSimulinkBlockHandle([mdl '/S1/G'])==-1,'Goto was not removed.');
assert(getSimulinkBlockHandle([mdl '/S2/F'])==-1,'From was not removed.');
assert(getSimulinkBlockHandle([mdl '/S1/gx'])>0,'Source-side hierarchy port missing.');
assert(getSimulinkBlockHandle([mdl '/S2/gx'])>0,'Destination-side hierarchy port missing.');
assert(connected([mdl '/S2/B'],'in'),'B lost its input after conversion.');
assert(numel(find_system(mdl,'BlockType','Goto'))==0,'Goto remains.');
assert(numel(find_system(mdl,'BlockType','From'))==0,'From remains.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S1/G'])>0,'Undo did not restore the Goto.');
assert(getSimulinkBlockHandle([mdl '/S2/F'])>0,'Undo did not restore the From.');
assert(connected([mdl '/S1/A'],'out'),'Undo did not restore A -> Goto.');
assert(connected([mdl '/S2/B'],'in'),'Undo did not restore From -> B.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/S1/G'])==-1,'Redo left the Goto.');
assert(connected([mdl '/S2/B'],'in'),'Redo lost B input.');
ctx.undoStack().undo();
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="convertGotoFroms"),'ConvertGotoFroms missing from registry.');
fprintf('test_goto_cross_system: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
