function test_break_subsystem()
%TEST_BREAK_SUBSYSTEM R2023b regression for expanding a subsystem with undo.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_bs_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/I1'],'Position',[20 300 50 314]);
add_block('built-in/Inport',[mdl '/I2'],'Position',[20 100 50 114]);
add_block('built-in/SubSystem',[mdl '/S'],'Position',[200 80 300 340]);
add_block('built-in/Outport',[mdl '/O1'],'Position',[500 300 530 314]);
add_block('built-in/Outport',[mdl '/O2'],'Position',[500 100 530 114]);
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',[mdl '/S/alpha'],'Position',[20 220 50 234]);
add_block('built-in/Inport',[mdl '/S/beta'],'Position',[20 40 50 54]);
add_block('built-in/Gain',[mdl '/S/gA'],'Position',[120 215 170 239]);
add_block('built-in/Gain',[mdl '/S/gB'],'Position',[120 35 170 59]);
add_block('built-in/Outport',[mdl '/S/yA'],'Position',[230 220 260 234]);
add_block('built-in/Outport',[mdl '/S/yB'],'Position',[230 40 260 54]);
add_line([mdl '/S'],'alpha/1','gA/1'); add_line([mdl '/S'],'gA/1','yA/1');
add_line([mdl '/S'],'beta/1','gB/1'); add_line([mdl '/S'],'gB/1','yB/1');
add_line(mdl,'I1/1','S/1'); add_line(mdl,'I2/1','S/2');
add_line(mdl,'S/1','O1/1'); add_line(mdl,'S/2','O2/1');
sPos=get_param([mdl '/S'],'Position');
alphaPos=get_param([mdl '/S/alpha'],'Position'); betaPos=get_param([mdl '/S/beta'],'Position');
gAPos=get_param([mdl '/S/gA'],'Position'); gBPos=get_param([mdl '/S/gB'],'Position');
yAPos=get_param([mdl '/S/yA'],'Position'); yBPos=get_param([mdl '/S/yB'],'Position');
ctx=simunanju.Context(mdl,{get_param([mdl '/S'],'Handle')});
r=simunanju.ops.breakSubsystem(ctx,ctx.Selection);
assert(r.expanded==string([mdl '/S']),'Wrong expanded path.');
assert(getSimulinkBlockHandle([mdl '/S'])==-1,'Subsystem was not removed.');
assert(getSimulinkBlockHandle([mdl '/gA'])>0,'gA was not moved out.');
assert(getSimulinkBlockHandle([mdl '/gB'])>0,'gB was not moved out.');
assert(destBlock([mdl '/I1'])==string([mdl '/gA']),'I1 is not connected to gA after break.');
assert(destBlock([mdl '/I2'])==string([mdl '/gB']),'I2 is not connected to gB after break.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/S'])>0,'Undo did not recreate the subsystem.');
assert(isequal(get_param([mdl '/S'],'Position'),sPos),'Undo did not restore the subsystem position.');
assert(all(isfield(get_param([mdl '/S/alpha'],'ObjectParameters'),{'Port'})),'alpha missing.');
assert(string(get_param([mdl '/S/alpha'],'Name'))=="alpha",'Input port name alpha was not restored.');
assert(string(get_param([mdl '/S/beta'],'Name'))=="beta",'Input port name beta was not restored.');
assert(string(get_param([mdl '/S/yA'],'Name'))=="yA",'Output port name yA was not restored.');
assert(string(get_param([mdl '/S/yB'],'Name'))=="yB",'Output port name yB was not restored.');
assert(str2double(get_param([mdl '/S/alpha'],'Port'))==1,'alpha lost port 1.');
assert(str2double(get_param([mdl '/S/beta'],'Port'))==2,'beta lost port 2.');
assert(str2double(get_param([mdl '/S/yA'],'Port'))==1,'yA lost port 1.');
assert(str2double(get_param([mdl '/S/yB'],'Port'))==2,'yB lost port 2.');
assert(isequal(get_param([mdl '/S/alpha'],'Position'),alphaPos),'alpha position not restored.');
assert(isequal(get_param([mdl '/S/beta'],'Position'),betaPos),'beta position not restored.');
assert(isequal(get_param([mdl '/S/gA'],'Position'),gAPos),'gA position not restored.');
assert(isequal(get_param([mdl '/S/gB'],'Position'),gBPos),'gB position not restored.');
assert(isequal(get_param([mdl '/S/yA'],'Position'),yAPos),'yA position not restored.');
assert(isequal(get_param([mdl '/S/yB'],'Position'),yBPos),'yB position not restored.');
assert(destBlock([mdl '/I1'])==string([mdl '/S']),'I1 is not connected to S after undo.');
ctx.undoStack().redo();
assert(getSimulinkBlockHandle([mdl '/S'])==-1,'Redo did not break the subsystem again.');
assert(getSimulinkBlockHandle([mdl '/gA'])>0,'Redo left gA inside.');
ctx.undoStack().undo();
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="breakSubsystem"),'BreakSubsystem is missing from the registry.');
fprintf('test_break_subsystem: all assertions passed\n');
end

function b=destBlock(srcPath)
p=get_param(srcPath,'PortHandles');
l=get_param(p.Outport(1),'Line');
b="";
if l<=0, return; end
r=l; q=get_param(r,'LineParent');
while q>0, r=q; q=get_param(r,'LineParent'); end
for sg=segments(r)'
    dps=get_param(sg,'DstPortHandle');
    for dp=reshape(dps,1,[])
        if dp>0, b=string(get_param(dp,'Parent')); return; end
    end
end
end

function s=segments(root)
s=root; todo=root;
while ~isempty(todo)
    x=todo(1); todo(1)=[];
    ch=get_param(x,'LineChildren'); ch=ch(ch>0);
    s=[s;ch(:)]; todo=[todo;ch(:)]; %#ok<AGROW>
end
s=unique(s,'stable');
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
