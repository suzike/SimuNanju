function test_higher_level_signals()
%TEST_HIGHER_LEVEL_SIGNALS R2023b regression for S3/S4 signal ports.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_hl_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/SubSystem',[mdl '/S1'],'Position',[100 100 300 260]);
add_block('built-in/SubSystem',[mdl '/S1/S2'],'Position',[60 60 220 180]);
for b={'In1','Out1'}
    p=[mdl '/S1/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
    p=[mdl '/S1/S2/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Gain',[mdl '/S1/S2/G'],'Position',[40 40 100 80]);
ctx=simunanju.Context([mdl '/S1/S2'],{});
n1=numel(find_system([mdl '/S1'],'SearchDepth',1,'Type','Block','BlockType','Inport'));
n2=numel(find_system([mdl '/S1/S2'],'SearchDepth',1,'Type','Block','BlockType','Inport'));
r=simunanju.ops.addInputFromHigherLevel(ctx,struct('SourceLevel',mdl,'Name',"inp"));
assert(getSimulinkBlockHandle([mdl '/inp'])>0,'Top-level input port missing.');
assert(getSimulinkBlockHandle([mdl '/S1/inp'])>0,'Intermediate input port missing.');
assert(getSimulinkBlockHandle([mdl '/S1/S2/inp'])>0,'Target input port missing.');
assert(numel(find_system([mdl '/S1'],'SearchDepth',1,'Type','Block','BlockType','Inport'))==n1+1, ...
    'S1 input count did not increase.');
assert(numel(find_system([mdl '/S1/S2'],'SearchDepth',1,'Type','Block','BlockType','Inport'))==n2+1, ...
    'S2 input count did not increase.');
assert(connected([mdl '/inp'],'out'),'Top-level input is not connected.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/inp'])==-1,'Undo left the top-level input.');
assert(getSimulinkBlockHandle([mdl '/S1/inp'])==-1,'Undo left the intermediate input.');
assert(getSimulinkBlockHandle([mdl '/S1/S2/inp'])==-1,'Undo left the target input.');
assert(numel(find_system([mdl '/S1/S2'],'SearchDepth',1,'Type','Block','BlockType','Inport'))==n2, ...
    'Undo did not restore S2 input count.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/S1/S2/inp'])>0,'Redo did not recreate the target input.');
ctx.undoStack().undo();
% Output up: source Gain inside S2, destination top.
ctx2=simunanju.Context([mdl '/S1/S2'],{get_param([mdl '/S1/S2/G'],'Handle')});
r2=simunanju.ops.addOutputUpToHigherLevel(ctx2,struct('DestLevel',mdl, ...
    'Name',"outp",'SourceBlock',get_param([mdl '/S1/S2/G'],'Handle')));
assert(getSimulinkBlockHandle([mdl '/outp'])>0,'Top-level output port missing.');
assert(getSimulinkBlockHandle([mdl '/S1/outp'])>0,'Intermediate output port missing.');
assert(getSimulinkBlockHandle([mdl '/S1/S2/outp'])>0,'Source output port missing.');
assert(connected([mdl '/S1/S2/G'],'out'),'Source Gain is not connected to the new output.');
assert(connected([mdl '/outp'],'in'),'Top-level output is not connected.');
ctx2.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/outp'])==-1,'Undo left the top-level output.');
assert(getSimulinkBlockHandle([mdl '/S1/S2/outp'])==-1,'Undo left the source output.');
assert(~connected([mdl '/S1/S2/G'],'out') && isempty(simunanju.ops.orphanLines(mdl)), ...
    'Undo left a floating source stub.');
ctx2.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/outp'])>0,'Redo did not recreate the output path.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="addInputFromHigherLevel"),'AddInputFromHigherLevel missing from registry.');
assert(any(ids=="addOutputUpToHigherLevel"),'AddOutputUpToHigherLevel missing from registry.');
fprintf('test_higher_level_signals: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
