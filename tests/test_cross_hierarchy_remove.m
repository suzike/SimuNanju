function test_cross_hierarchy_remove()
%TEST_CROSS_HIERARCHY_REMOVE R2023b regression for S5 port cleanup.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_xr_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/I'],'Position',[20 100 50 114]);
add_block('built-in/SubSystem',[mdl '/S'],'Position',[200 80 340 200]);
add_block('built-in/Outport',[mdl '/O'],'Position',[500 100 530 114]);
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',[mdl '/S/si'],'Position',[20 60 50 74]);
add_block('built-in/Gain',[mdl '/S/A'],'Position',[100 55 150 79]);
add_block('built-in/Outport',[mdl '/S/so'],'Position',[220 60 250 74]);
add_line([mdl '/S'],'si/1','A/1'); add_line([mdl '/S'],'A/1','so/1');
add_line(mdl,'I/1','S/1'); add_line(mdl,'S/1','O/1');
% Forward from A inside S: remove A->so, then S->O and the subsystem Outport.
ctx=simunanju.Context([mdl '/S'],{get_param([mdl '/S/A'],'Handle')});
r=simunanju.ops.removeSignalForward(ctx,get_param([mdl '/S/A'],'Handle'));
assert(getSimulinkBlockHandle([mdl '/S/so'])==-1,'Subsystem Outport was not removed.');
assert(numel(get_param([mdl '/S'],'PortHandles').Outport)==0,'S output port was not removed.');
assert(~connected([mdl '/O'],'in'),'Top-level Outport still connected.');
assert(any(r.removedPorts==string([mdl '/S/so'])),'Removed port was not reported.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/so'])>0,'Undo did not restore the subsystem Outport.');
assert(connected([mdl '/O'],'in'),'Undo did not restore S -> O.');
assert(sourceBlock([mdl '/O'])==string([mdl '/S']),'Undo did not restore the original source.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/S/so'])==-1,'Redo did not remove the Outport again.');
ctx.undoStack().undo();
% Forward from I: enter S, remove si->A, delete the subsystem Inport.
ctx2=simunanju.Context(mdl,{get_param([mdl '/I'],'Handle')});
r2=simunanju.ops.removeSignalForward(ctx2,get_param([mdl '/I'],'Handle'));
assert(getSimulinkBlockHandle([mdl '/S/si'])==-1,'Subsystem Inport was not removed.');
assert(~connected([mdl '/I'],'out'),'I output still connected.');
assert(any(r2.removedPorts==string([mdl '/S/si'])),'Removed Inport was not reported.');
assert(any(r2.destinations==string([mdl '/S/A'])),'Gain A was not reported as losing input.');
ctx2.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/si'])>0,'Undo did not restore the Inport.');
assert(connected([mdl '/I'],'out'),'Undo did not restore I -> S.');
assert(connected([mdl '/S/A'],'in'),'Undo did not restore si -> A.');
% Backward from A input: remove si and the subsystem Inport.
ctx3=simunanju.Context([mdl '/S'],{get_param([mdl '/S/A'],'Handle')});
r3=simunanju.ops.removeSignalBackward(ctx3,get_param([mdl '/S/A'],'Handle'), ...
    struct('Port',1));
assert(getSimulinkBlockHandle([mdl '/S/si'])==-1,'Backward did not remove the subsystem Inport.');
assert(~connected([mdl '/I'],'out'),'Backward left I connected.');
assert(any(r3.removedPorts==string([mdl '/S/si'])),'Backward did not report the removed Inport.');
ctx3.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/si'])>0,'Backward undo did not restore the Inport.');
assert(connected([mdl '/I'],'out'),'Backward undo did not restore I -> S.');
assert(connected([mdl '/S/A'],'in'),'Backward undo did not restore si -> A.');
% Backward from O input: enter S through its Outport and remove it.
ctx4=simunanju.Context(mdl,{get_param([mdl '/O'],'Handle')});
r4=simunanju.ops.removeSignalBackward(ctx4,get_param([mdl '/O'],'Handle'), ...
    struct('Port',1));
assert(getSimulinkBlockHandle([mdl '/S/so'])==-1,'Backward did not remove the internal Outport.');
assert(~connected([mdl '/O'],'in'),'Backward left O connected.');
assert(any(r4.removedPorts==string([mdl '/S/so'])),'Backward did not report the internal Outport.');
ctx4.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/so'])>0,'Backward undo did not restore the Outport.');
assert(connected([mdl '/O'],'in'),'Backward undo did not restore S -> O.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="removeSignalForward"),'RemoveSignalForward missing from registry.');
fprintf('test_cross_hierarchy_remove: all assertions passed\n');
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
