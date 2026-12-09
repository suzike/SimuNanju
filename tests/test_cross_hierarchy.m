function test_cross_hierarchy()
%TEST_CROSS_HIERARCHY R2023b regression for cross-system signal creation.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_ch_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/SubSystem',[mdl '/S1'],'Position',[100 100 220 180]);
add_block('built-in/SubSystem',[mdl '/S2'],'Position',[300 100 420 180]);
for s={'S1','S2'}
    b=[mdl '/' s{1}];
    lines=find_system(b,'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
    for p={'In1','Out1'}
        q=[b '/' p{1}]; if getSimulinkBlockHandle(q)>0, delete_block(q); end
    end
end
add_block('built-in/Gain',[mdl '/S1/A'],'Position',[40 40 90 80]);
add_block('built-in/Gain',[mdl '/S2/B'],'Position',[40 40 90 80]);
r=simunanju.ops.connectAcrossHierarchy([mdl '/S1/A'],1,[mdl '/S2/B'],1, ...
    struct('PortName',"sig"));
assert(numel(r.blocks)==2,'Expected two hierarchy ports, got %d.',numel(r.blocks));
assert(getSimulinkBlockHandle([mdl '/S1/sig'])>0,'Source Outport was not created.');
assert(getSimulinkBlockHandle([mdl '/S2/sig'])>0,'Destination Inport was not created.');
assert(connected([mdl '/S1/A'],'out'),'A output is not connected.');
assert(connected([mdl '/S2/B'],'in'),'B input is not connected.');
assert(connected([mdl '/S1'],'out'),'S1 output is not connected.');
assert(connected([mdl '/S2'],'in'),'S2 input is not connected.');
simunanju.ops.removeCreatedPath(r);
assert(getSimulinkBlockHandle([mdl '/S1/sig'])==-1,'Undo left the source Outport.');
assert(getSimulinkBlockHandle([mdl '/S2/sig'])==-1,'Undo left the destination Inport.');
assert(~connected([mdl '/S1/A'],'out'),'Undo left A connected.');
assert(~connected([mdl '/S2/B'],'in'),'Undo left B connected.');
r2=simunanju.ops.connectAcrossHierarchy([mdl '/S1/A'],1,[mdl '/S2/B'],1, ...
    struct('PortName',"sig"));
assert(numel(r2.blocks)==2,'Redo did not recreate the hierarchy ports.');
simunanju.ops.removeCreatedPath(r2);
% Ancestor -> descendant: top Gain into a subsystem input.
add_block('built-in/Gain',[mdl '/T'],'Position',[100 300 160 340]);
r3=simunanju.ops.connectAcrossHierarchy([mdl '/T'],1,[mdl '/S2/B'],1, ...
    struct('PortName',"direct"));
assert(numel(r3.blocks)==1,'Ancestor/descendant path should create one Inport.');
assert(getSimulinkBlockHandle([mdl '/S2/direct'])>0,'Descendant Inport missing.');
assert(connected([mdl '/S2'],'in'),'Subsystem input is not connected.');
simunanju.ops.removeCreatedPath(r3);
assert(~connected([mdl '/T'],'out'),'Undo left top Gain connected.');
% Same system: direct line only.
add_block('built-in/Gain',[mdl '/X'],'Position',[100 400 160 440]);
add_block('built-in/Gain',[mdl '/Y'],'Position',[300 400 360 440]);
r4=simunanju.ops.connectAcrossHierarchy([mdl '/X'],1,[mdl '/Y'],1,struct());
assert(isempty(r4.blocks),'Same-system connection should create no ports.');
assert(numel(r4.lines)==1,'Same-system connection should create one line.');
simunanju.ops.removeCreatedPath(r4);
assert(~connected([mdl '/Y'],'in'),'Undo left same-system line.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="addCrossHierarchySignal"),'AddCrossHierarchySignal missing from registry.');
fprintf('test_cross_hierarchy: all assertions passed\n');
end

function tf=connected(blockPath,direction)
p=get_param(blockPath,'PortHandles');
if strcmp(direction,'out'), h=p.Outport; else, h=p.Inport; end
tf=~isempty(h)&&all(arrayfun(@(x) get_param(x,'Line')>0,h));
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
