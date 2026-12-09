function test_split_bus_by_destinations()
%TEST_SPLIT_BUS_BY_DESTINATIONS R2023b regression for destination grouping.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_sbd_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
for k=1:3
    add_block('built-in/Gain',sprintf('%s/G%d',mdl,k),'Position',[40 40+80*(k-1) 90 80+80*(k-1)]);
end
add_block('built-in/BusCreator',[mdl '/BC'],'Position',[180 60 220 220],'Inputs','3');
add_block('built-in/BusSelector',[mdl '/BS'],'Position',[300 80 340 220]);
add_block('built-in/Sum',[mdl '/D1'],'Position',[480 100 520 160],'Inputs','++');
add_block('built-in/Sum',[mdl '/D2'],'Position',[480 220 520 280],'Inputs','++');
for k=1:3
    add_line(mdl,sprintf('G%d/1',k),sprintf('BC/%d',k));
    l=lineRoot(get_param(get_param(sprintf('%s/G%d',mdl,k),'PortHandles').Outport(1),'Line'));
    set_param(l,'Name',char("s"+string(k)));
end
set_param([mdl '/BS'],'OutputSignals','s1,s2,s3');
add_line(mdl,'BC/1','BS/1');
add_line(mdl,'BS/1','D1/1'); add_line(mdl,'BS/2','D1/2');
add_line(mdl,'BS/2','D2/1'); add_line(mdl,'BS/3','D2/2');
ctx=simunanju.Context(mdl,{get_param([mdl '/BS'],'Handle')});
r=simunanju.ops.splitBusSelectorByDestinations(ctx,get_param([mdl '/BS'],'Handle'));
assert(getSimulinkBlockHandle([mdl '/BS'])==-1,'Original selector was not removed.');
assert(numel(r.created)==2,'Expected two destination selectors, got %d.',numel(r.created));
sel1=""; sel2="";
for k=1:numel(r.created)
    out=string(get_param(char(r.created(k)),'OutputSignals'));
    if contains(out,'s1'), sel1=r.created(k); end
    if contains(out,'s3'), sel2=r.created(k); end
end
assert(strlength(sel1)>0&&strlength(sel2)>0,'Selectors were not grouped by destination.');
assert(sourceBlock([mdl '/D1'])==sel1,'D1 is not fed by the s1/s2 selector.');
assert(sourceBlock([mdl '/D2'])==sel2,'D2 is not fed by the s2/s3 selector.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/BS'])>0,'Undo did not restore the original selector.');
assert(string(get_param([mdl '/BS'],'OutputSignals'))=="s1,s2,s3",'Undo lost outputs.');
assert(sourceBlock([mdl '/D1'])==string([mdl '/BS']),'Undo did not restore D1.');
assert(sourceBlock([mdl '/D2'])==string([mdl '/BS']),'Undo did not restore D2.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/BS'])==-1,'Redo left the original selector.');
assert(numel(find_system(mdl,'SearchDepth',1,'Type','Block','BlockType','BusSelector'))==2, ...
    'Redo did not recreate two selectors.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="splitBusSelectorByDestinations"),'Action missing from registry.');
fprintf('test_split_bus_by_destinations: all assertions passed\n');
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
