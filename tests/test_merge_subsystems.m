function test_merge_subsystems()
%TEST_MERGE_SUBSYSTEMS R2023b regression for merging two subsystems.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_ms_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/I1'],'Position',[20 100 50 114]);
add_block('built-in/Inport',[mdl '/I2'],'Position',[20 300 50 314]);
add_block('built-in/SubSystem',[mdl '/S1'],'Position',[150 80 280 180]);
add_block('built-in/SubSystem',[mdl '/S2'],'Position',[150 280 280 380]);
add_block('built-in/Outport',[mdl '/O1'],'Position',[450 100 480 114]);
add_block('built-in/Outport',[mdl '/O2'],'Position',[450 300 480 314]);
for s={'S1','S2'}
    b=[mdl '/' s{1}];
    lines=find_system(b,'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
    for p={'In1','Out1'}
        q=[b '/' p{1}]; if getSimulinkBlockHandle(q)>0, delete_block(q); end
    end
end
add_block('built-in/Inport',[mdl '/S1/i1'],'Position',[20 60 50 74]);
add_block('built-in/Gain',[mdl '/S1/A'],'Position',[100 55 150 79]);
add_block('built-in/Outport',[mdl '/S1/o1'],'Position',[210 60 240 74]);
add_line([mdl '/S1'],'i1/1','A/1'); add_line([mdl '/S1'],'A/1','o1/1');
add_block('built-in/Inport',[mdl '/S2/i2'],'Position',[20 60 50 74]);
add_block('built-in/Gain',[mdl '/S2/B'],'Position',[100 55 150 79]);
add_block('built-in/Outport',[mdl '/S2/o2'],'Position',[210 60 240 74]);
add_line([mdl '/S2'],'i2/1','B/1'); add_line([mdl '/S2'],'B/1','o2/1');
add_line(mdl,'I1/1','S1/1'); add_line(mdl,'S1/1','O1/1');
add_line(mdl,'I2/1','S2/1'); add_line(mdl,'S2/1','O2/1');
pos2=get_param([mdl '/S2'],'Position');
Simulink.Annotation([mdl '/S2/note'],'Text','source note','Position',[30 150]);
ctx=simunanju.Context(mdl,{get_param([mdl '/S1'],'Handle'),get_param([mdl '/S2'],'Handle')});
r=simunanju.ops.mergeSubsystems(ctx,ctx.Selection,struct('IntoIndex',1));
assert(getSimulinkBlockHandle([mdl '/S2'])==-1,'Source subsystem was not removed.');
assert(getSimulinkBlockHandle([mdl '/S1/A'])>0&&getSimulinkBlockHandle([mdl '/S1/B'])>0, ...
    'A and B are not both inside the target subsystem.');
assert(getSimulinkBlockHandle([mdl '/S1/i1'])>0&&getSimulinkBlockHandle([mdl '/S1/i2'])>0, ...
    'Merged input ports are missing.');
assert(getSimulinkBlockHandle([mdl '/S1/o1'])>0&&getSimulinkBlockHandle([mdl '/S1/o2'])>0, ...
    'Merged output ports are missing.');
assert(connected([mdl '/S1'],'in'),'Target inputs are not connected after merge.');
assert(connected([mdl '/S1'],'out'),'Target outputs are not connected after merge.');
assert(sourceBlock([mdl '/O2'])==string([mdl '/S1']),'O2 is not fed by the merged subsystem.');
assert(hasAnnotation([mdl '/S1'],'source note'),'Source annotation was not merged into S1.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S2'])>0,'Undo did not recreate S2.');
assert(isequal(get_param([mdl '/S2'],'Position'),pos2),'Undo did not restore S2 position.');
assert(getSimulinkBlockHandle([mdl '/S2/B'])>0,'Undo did not restore B inside S2.');
assert(getSimulinkBlockHandle([mdl '/S1/B'])==-1,'Undo left B inside S1.');
assert(sourceBlock([mdl '/O2'])==string([mdl '/S2']),'Undo did not restore O2 to S2.');
assert(hasAnnotation([mdl '/S2'],'source note'),'Undo did not restore the source annotation.');
assert(~hasAnnotation([mdl '/S1'],'source note'),'Undo left the copied annotation in S1.');
assert(sourceBlock([mdl '/O1'])==string([mdl '/S1']),'Undo disturbed O1.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/S2'])==-1,'Redo left S2.');
assert(getSimulinkBlockHandle([mdl '/S1/B'])>0,'Redo did not merge B.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="mergeSubsystems"),'MergeSubsystems missing from registry.');
fprintf('test_merge_subsystems: all assertions passed\n');
end

function tf=hasAnnotation(S,text)
h=find_system(char(S),'FindAll','on','Type','annotation');
if ischar(h), h={h}; elseif ~iscell(h), h=num2cell(h); end
tf=false;
for k=1:numel(h)
    if string(get_param(h{k},'Text'))==string(text), tf=true; return; end
end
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
