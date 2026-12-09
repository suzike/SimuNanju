function test_rename_forward()
%TEST_RENAME_FORWARD R2023b regression for signal/port forward renaming.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_rf_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
% Top signal: G -> {Outport sig, subsystem S -> Outport sigOut}
add_block('built-in/Gain',[mdl '/G'],'Position',[100 100 160 140]);
add_block('built-in/Outport',[mdl '/sig'],'Position',[420 80 450 94]);
add_block('built-in/Outport',[mdl '/sigOut'],'Position',[420 180 450 194]);
add_block('built-in/SubSystem',[mdl '/S'],'Position',[240 150 340 220]);
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',[mdl '/S/sig'],'Position',[20 60 50 74]);
add_block('built-in/Gain',[mdl '/S/g'],'Position',[100 55 150 79]);
add_block('built-in/Outport',[mdl '/S/sigOut'],'Position',[210 60 240 74]);
add_line([mdl '/S'],'sig/1','g/1'); add_line([mdl '/S'],'g/1','sigOut/1');
add_line(mdl,'G/1','sig/1'); add_line(mdl,'G/1','S/1'); add_line(mdl,'S/1','sigOut/1');
topRoot=lineRoot(get_param(get_param([mdl '/G'],'PortHandles').Outport(1),'Line'));
set_param(topRoot,'Name','sig');
inRoot=lineRoot(get_param(get_param([mdl '/S/sig'],'PortHandles').Outport(1),'Line'));
set_param(inRoot,'Name','sig');
outRoot=lineRoot(get_param(get_param([mdl '/S'],'PortHandles').Outport(1),'Line'));
assert(strlength(string(get_param(outRoot,'Name')))==0,'Test setup: S output should start unnamed.');
ctx=simunanju.Context(mdl,{get_param([mdl '/G'],'Handle')});
plan=simunanju.ops.renameForward(ctx,{get_param([mdl '/G'],'Handle')},struct('PlanOnly',true));
assert(plan.oldName=="sig",'Old name inference failed.');
assert(numel(plan.ports)==2,'Expected two matching ports, got %d.',numel(plan.ports));
r=simunanju.ops.renameForward(ctx,{get_param([mdl '/G'],'Handle')},struct('NewName',"alpha"));
assert(r.applied,'Rename was not applied.');
assert(getSimulinkBlockHandle([mdl '/alpha'])>0,'Top Outport was not renamed.');
assert(getSimulinkBlockHandle([mdl '/sig'])==-1,'Old top Outport still exists.');
assert(getSimulinkBlockHandle([mdl '/S/alpha'])>0,'Subsystem Inport was not renamed.');
assert(getSimulinkBlockHandle([mdl '/S/sigOut'])>0,'Unmatched subsystem Outport was renamed.');
assert(getSimulinkBlockHandle([mdl '/sigOut'])>0,'Unmatched top Outport was renamed.');
assert(all(lineNames(topRoot)=="alpha"),'Root line segments were not renamed.');
assert(all(lineNames(inRoot)=="alpha"),'Subsystem line segments were not renamed.');
assert(strlength(string(get_param(outRoot,'Name')))==0, ...
    'A line after a transforming block must keep its own (unnamed) signal identity.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/sig'])>0,'Undo did not restore the top Outport.');
assert(getSimulinkBlockHandle([mdl '/S/sig'])>0,'Undo did not restore the subsystem Inport.');
assert(getSimulinkBlockHandle([mdl '/alpha'])==-1,'Undo left a renamed top port.');
assert(string(get_param(topRoot,'Name'))=="sig",'Undo did not restore the top line.');
assert(string(get_param(inRoot,'Name'))=="sig",'Undo did not restore the subsystem line.');
assert(strlength(string(get_param(outRoot,'Name')))==0,'Undo did not clear the propagated line.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/alpha'])>0,'Redo did not rename the top Outport.');
assert(string(get_param(topRoot,'Name'))=="alpha",'Redo did not rename the line.');
ctx.undoStack().undo();
% Name conflict: no partial edits are allowed.
add_block('built-in/Outport',[mdl '/alpha'],'Position',[420 200 450 214]);
try
    simunanju.ops.renameForward(ctx,{get_param([mdl '/G'],'Handle')},struct('NewName',"alpha"));
    error('test:expected','Renaming onto an existing name should fail.');
catch ME
    assert(strcmp(ME.identifier,'simunanju:rename:Conflict'),'Unexpected error: %s',ME.message);
end
assert(getSimulinkBlockHandle([mdl '/sig'])>0,'Conflict check changed the top Outport.');
assert(string(get_param(topRoot,'Name'))=="sig",'Conflict check changed the line label.');
delete_block([mdl '/alpha']);
% Ambiguous old names across the selection.
add_block('built-in/Inport',[mdl '/I2'],'Position',[20 300 50 314]);
add_block('built-in/Gain',[mdl '/G2'],'Position',[100 295 160 335]);
add_line(mdl,'I2/1','G2/1');
r2=lineRoot(get_param(get_param([mdl '/I2'],'PortHandles').Outport(1),'Line'));
set_param(r2,'Name','other');
try
    simunanju.ops.renameForward(ctx, ...
        {get_param([mdl '/G'],'Handle'),get_param([mdl '/G2'],'Handle')}, ...
        struct('NewName',"beta"));
    error('test:expected','Differently named signals should be ambiguous.');
catch ME
    assert(strcmp(ME.identifier,'simunanju:rename:AmbiguousOld'), ...
        'Unexpected ambiguity error: %s',ME.message);
end
assert(string(get_param(r2,'Name'))=="other",'Ambiguity check changed a label.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="renameSignalForward"),'RenameForward is missing from the registry.');
fprintf('test_rename_forward: all assertions passed\n');
end

function names=lineNames(root)
segs=root; todo=root;
while ~isempty(todo)
    s=todo(1); todo(1)=[];
    ch=get_param(s,'LineChildren'); ch=ch(ch>0);
    segs=[segs;ch(:)]; %#ok<AGROW>
    todo=[todo;ch(:)]; %#ok<AGROW>
end
names=arrayfun(@(s) string(get_param(s,'Name')),unique(segs,'stable'));
end

function r=lineRoot(l)
r=l;
p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
