function test_create_inmap()
%TEST_CREATE_INMAP R2023b regression for bus input InMap generation.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_im_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
for k=1:3
    add_block('built-in/Gain',sprintf('%s/G%d',mdl,k),'Position',[40 40+80*(k-1) 90 80+80*(k-1)]);
end
add_block('built-in/BusCreator',[mdl '/BC'],'Position',[180 60 220 220],'Inputs','3');
add_block('built-in/SubSystem',[mdl '/S'],'Position',[300 80 460 240]);
for k=1:3
    add_line(mdl,sprintf('G%d/1',k),sprintf('BC/%d',k));
    l=lineRoot(get_param(get_param(sprintf('%s/G%d',mdl,k),'PortHandles').Outport(1),'Line'));
    set_param(l,'Name',char("s"+string(k)));
end
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',[mdl '/S/bus'],'Position',[20 60 50 74]);
add_block('built-in/BusSelector',[mdl '/S/BS'],'Position',[130 40 170 140],'OutputSignals','s1,s3');
add_block('built-in/Gain',[mdl '/S/g1'],'Position',[230 40 280 80]);
add_block('built-in/Gain',[mdl '/S/g3'],'Position',[230 120 280 160]);
add_block('built-in/Outport',[mdl '/S/o1'],'Position',[350 40 380 54]);
add_block('built-in/Outport',[mdl '/S/o3'],'Position',[350 120 380 134]);
add_line(mdl,'BC/1','S/1');
add_block('built-in/SubSystem',[mdl '/S/N'],'Position',[130 200 260 300]);
linesN=find_system([mdl '/S/N'],'FindAll','on','Type','line'); if ~isempty(linesN), delete_line(linesN); end
for b={'In1','Out1'}
    q=[mdl '/S/N/' b{1}]; if getSimulinkBlockHandle(q)>0, delete_block(q); end
end
add_block('built-in/Inport',[mdl '/S/N/bn'],'Position',[20 40 50 54]);
add_block('built-in/BusSelector',[mdl '/S/N/NS'],'Position',[100 20 140 100],'OutputSignals','s2');
add_block('built-in/Gain',[mdl '/S/N/ng'],'Position',[200 35 250 75]);
add_line([mdl '/S/N'],'bn/1','NS/1'); add_line([mdl '/S/N'],'NS/1','ng/1');
add_line([mdl '/S'],'bus/1','BS/1');
add_line([mdl '/S'],'bus/1','N/1');
add_line([mdl '/S'],'BS/1','g1/1'); add_line([mdl '/S'],'BS/2','g3/1');
add_line([mdl '/S'],'g1/1','o1/1'); add_line([mdl '/S'],'g3/1','o3/1');
ctx=simunanju.Context(mdl,{get_param([mdl '/S'],'Handle')});
r=simunanju.ops.createInMap(ctx,get_param([mdl '/S'],'Handle'));
assert(numel(r.created)==1,'Expected one InMap, got %d.',numel(r.created));
assert(getSimulinkBlockHandle([mdl '/S/InMap_bus'])>0,'InMap subsystem missing.');
assert(sourceBlock([mdl '/S/BS'])==string([mdl '/S/InMap_bus']),'BS is not fed by the InMap.');
assert(sourceBlock([mdl '/S/InMap_bus'])==string([mdl '/S/bus']),'InMap is not fed by the bus Inport.');
inbs=find_system([mdl '/S/InMap_bus'],'SearchDepth',1,'Type','Block','BlockType','BusSelector');
assert(numel(inbs)==1,'InMap Bus Selector missing.');
outs=string(get_param(inbs{1},'OutputSignals'));
assert(contains(outs,'s1')&&contains(outs,'s2')&&contains(outs,'s3'), ...
    'InMap did not include nested-selector elements.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S/InMap_bus'])==-1,'Undo left the InMap.');
assert(sourceBlock([mdl '/S/BS'])==string([mdl '/S/bus']),'Undo did not restore the direct bus line.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/S/InMap_bus'])>0,'Redo did not recreate the InMap.');
assert(sourceBlock([mdl '/S/BS'])==string([mdl '/S/InMap_bus']),'Redo did not reroute through the InMap.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="createInMap"),'CreateInMap missing from registry.');
fprintf('test_create_inmap: all assertions passed\n');
end

function b=sourceBlock(blockPath)
p=get_param(blockPath,'PortHandles'); l=get_param(p.Inport(1),'Line');
b=""; if l<=0, return; end
r=lineRoot(l); sp=get_param(r,'SrcPortHandle');
if isscalar(sp)&&sp>0, b=string(get_param(sp,'Parent')); end
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
