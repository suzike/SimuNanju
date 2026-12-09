function test_merge_bus_selectors()
%TEST_MERGE_BUS_SELECTORS R2023b regression for merging Bus Selectors.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_mbs_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
for k=1:3
    add_block('built-in/Gain',sprintf('%s/G%d',mdl,k),'Position',[40 40+80*(k-1) 90 80+80*(k-1)]);
    add_block('built-in/Outport',sprintf('%s/O%d',mdl,k),'Position',[560 40+80*(k-1) 590 54+80*(k-1)]);
end
add_block('built-in/Outport',[mdl '/O4'],'Position',[560 280 590 294]);
add_block('built-in/BusCreator',[mdl '/BC'],'Position',[180 60 220 220],'Inputs','3');
add_block('built-in/BusSelector',[mdl '/BS1'],'Position',[300 60 340 140]);
add_block('built-in/BusSelector',[mdl '/BS2'],'Position',[300 200 340 300]);
for k=1:3
    add_line(mdl,sprintf('G%d/1',k),sprintf('BC/%d',k));
    l=lineRoot(get_param(get_param(sprintf('%s/G%d',mdl,k),'PortHandles').Outport(1),'Line'));
    set_param(l,'Name',char("s"+string(k)));
end
set_param([mdl '/BS1'],'OutputSignals','s1,s2');
set_param([mdl '/BS2'],'OutputSignals','s2,s3');
add_line(mdl,'BC/1','BS1/1'); add_line(mdl,'BC/1','BS2/1');
add_line(mdl,'BS1/1','O1/1'); add_line(mdl,'BS1/2','O2/1');
add_line(mdl,'BS2/1','O3/1'); add_line(mdl,'BS2/2','O4/1');
pos2=get_param([mdl '/BS2'],'Position');
ctx=simunanju.Context(mdl,{get_param([mdl '/BS1'],'Handle'),get_param([mdl '/BS2'],'Handle')});
r=simunanju.ops.mergeBusSelectors(ctx,ctx.Selection);
assert(getSimulinkBlockHandle([mdl '/BS2'])==-1,'Second selector was not removed.');
assert(string(get_param([mdl '/BS1'],'OutputSignals'))=="s1,s2,s3",'Union outputs are wrong.');
for k=1:4
    assert(sourceBlock(sprintf('%s/O%d',mdl,k))==string([mdl '/BS1']), ...
        sprintf('O%d is not fed by the merged selector.',k));
end
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/BS2'])>0,'Undo did not recreate BS2.');
assert(isequal(get_param([mdl '/BS2'],'Position'),pos2),'Undo moved BS2.');
assert(string(get_param([mdl '/BS1'],'OutputSignals'))=="s1,s2",'Undo did not restore BS1 outputs.');
assert(string(get_param([mdl '/BS2'],'OutputSignals'))=="s2,s3",'Undo did not restore BS2 outputs.');
assert(sourceBlock([mdl '/O3'])==string([mdl '/BS2']),'Undo did not restore O3 to BS2.');
assert(sourceBlock([mdl '/O4'])==string([mdl '/BS2']),'Undo did not restore O4 to BS2.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/BS2'])==-1,'Redo left BS2.');
assert(sourceBlock([mdl '/O4'])==string([mdl '/BS1']),'Redo did not merge O4.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="mergeBusSelectors"),'MergeBusSelectors missing from registry.');
fprintf('test_merge_bus_selectors: all assertions passed\n');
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
