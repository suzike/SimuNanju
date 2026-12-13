function test_split_bus_selector()
%TEST_SPLIT_BUS_SELECTOR R2023b regression for splitting a Bus Selector.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_sbs_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
for k=1:3
    add_block('built-in/Gain',sprintf('%s/G%d',mdl,k),'Position',[40 40+80*(k-1) 90 80+80*(k-1)]);
    add_block('built-in/Outport',sprintf('%s/O%d',mdl,k),'Position',[500 40+80*(k-1) 530 54+80*(k-1)]);
end
add_block('built-in/BusCreator',[mdl '/BC'],'Position',[180 60 220 220],'Inputs','3');
add_block('built-in/BusSelector',[mdl '/BS'],'Position',[300 80 340 200],'OutputSignals','s1,s2,s3');
add_line(mdl,'BC/1','BS/1');
for k=1:3
    add_line(mdl,sprintf('G%d/1',k),sprintf('BC/%d',k));
    l=lineRoot(get_param(get_param(sprintf('%s/G%d',mdl,k),'PortHandles').Outport(1),'Line'));
    set_param(l,'Name',char("s"+string(k)));
    add_line(mdl,sprintf('BS/%d',k),sprintf('O%d/1',k));
end
add_block('built-in/Terminator',[mdl '/Tap'],'Position',[500 330 520 350]);
add_line(mdl,'BS/3','Tap/1','autorouting','on');
before=simunanju.layout.diagramSignature(mdl);
ctx=simunanju.Context(mdl,{get_param([mdl '/BS'],'Handle')});
r=simunanju.ops.splitBusSelector(ctx,get_param([mdl '/BS'],'Handle'), ...
    struct('AfterSignal',2));
assert(r.original==string([mdl '/BS']),'Reported original selector is wrong.');
assert(getSimulinkBlockHandle([mdl '/BusSelector'])>0,'Second selector was not created.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="s1,s2",'Original selector was not shrunk.');
assert(string(get_param([mdl '/BusSelector'],'OutputSignals'))=="s3",'New selector outputs are wrong.');
assert(sourceBlock([mdl '/O1'])==string([mdl '/BS']),'O1 moved unexpectedly.');
assert(sourceBlock([mdl '/O2'])==string([mdl '/BS']),'O2 moved unexpectedly.');
assert(sourceBlock([mdl '/O3'])==string([mdl '/BusSelector']),'O3 did not move to the new selector.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/BusSelector'])==-1,'Undo left the second selector.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="s1,s2,s3",'Undo did not restore outputs.');
assert(sourceBlock([mdl '/O3'])==string([mdl '/BS']),'Undo did not restore O3.');
assert(isequaln(simunanju.layout.diagramSignature(mdl),before),'Undo connected a receiver to the wrong output pin.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/BusSelector'])>0,'Redo did not recreate the selector.');
assert(sourceBlock([mdl '/O3'])==string([mdl '/BusSelector']),'Redo did not move O3.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="splitBusSelector"),'SplitBusSelector missing from registry.');
fprintf('test_split_bus_selector: all assertions passed\n');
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
