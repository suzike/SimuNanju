function test_move_interface()
%TEST_MOVE_INTERFACE R2023b regression for reordering subsystem ports.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_mi_' tag]);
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
add_block('built-in/Inport',[mdl '/S/A'],'Position',[20 220 50 234]);
add_block('built-in/Inport',[mdl '/S/B'],'Position',[20 40 50 54]);
add_block('built-in/Gain',[mdl '/S/gA'],'Position',[120 215 170 239]);
add_block('built-in/Gain',[mdl '/S/gB'],'Position',[120 35 170 59]);
add_block('built-in/Outport',[mdl '/S/yA'],'Position',[230 220 260 234]);
add_block('built-in/Outport',[mdl '/S/yB'],'Position',[230 40 260 54]);
add_line([mdl '/S'],'A/1','gA/1'); add_line([mdl '/S'],'gA/1','yA/1');
add_line([mdl '/S'],'B/1','gB/1'); add_line([mdl '/S'],'gB/1','yB/1');
add_line(mdl,'I1/1','S/1'); add_line(mdl,'I2/1','S/2');
add_line(mdl,'S/1','O1/1'); add_line(mdl,'S/2','O2/1');
assert(srcOfPort([mdl '/S'],1)==string([mdl '/I1']),'Setup: S/1 source is not I1.');
assert(srcOfPort([mdl '/S'],2)==string([mdl '/I2']),'Setup: S/2 source is not I2.');
ctx=simunanju.Context(mdl,{get_param([mdl '/S'],'Handle')});
r=simunanju.ops.moveInterface(ctx,get_param([mdl '/S'],'Handle'), ...
    struct('Direction',"in",'Order',["B","A"]));
assert(isequal(r.newOrder,["B";"A"]),'Input order report is wrong.');
assert(str2double(get_param([mdl '/S/B'],'Port'))==1,'B did not move to port 1.');
assert(str2double(get_param([mdl '/S/A'],'Port'))==2,'A did not move to port 2.');
assert(srcOfPort([mdl '/S'],1)==string([mdl '/I2']),'I2 did not follow B to port 1.');
assert(srcOfPort([mdl '/S'],2)==string([mdl '/I1']),'I1 did not follow A to port 2.');
assert(internalSource([mdl '/S/gA'])==string([mdl '/S/A']),'gA lost its A binding.');
assert(internalSource([mdl '/S/gB'])==string([mdl '/S/B']),'gB lost its B binding.');
ctx.undoStack().undo();
assert(str2double(get_param([mdl '/S/A'],'Port'))==1,'Undo did not restore A port 1.');
assert(str2double(get_param([mdl '/S/B'],'Port'))==2,'Undo did not restore B port 2.');
assert(srcOfPort([mdl '/S'],1)==string([mdl '/I1']),'Undo did not restore I1 to S/1.');
assert(srcOfPort([mdl '/S'],2)==string([mdl '/I2']),'Undo did not restore I2 to S/2.');
ctx.undoStack().redo();
assert(str2double(get_param([mdl '/S/A'],'Port'))==2,'Redo did not move A to port 2.');
assert(srcOfPort([mdl '/S'],1)==string([mdl '/I2']),'Redo did not move I2 to S/1.');
ctx.undoStack().undo();
% Output side: swap yA/yB and verify O1/O2 follow.
ctx2=simunanju.Context(mdl,{});
r2=simunanju.ops.moveInterface(ctx2,get_param([mdl '/S'],'Handle'), ...
    struct('Direction',"out",'Order',["yB","yA"]));
assert(isequal(r2.newOrder,["yB";"yA"]),'Output order report is wrong.');
assert(str2double(get_param([mdl '/S/yB'],'Port'))==1,'yB did not move to output port 1.');
assert(dstOfPort([mdl '/S'],1)==string([mdl '/O2']),'O2 did not follow yB to port 1.');
assert(dstOfPort([mdl '/S'],2)==string([mdl '/O1']),'O1 did not follow yA to port 2.');
assert(internalSink([mdl '/S/yA'])==string([mdl '/S/gA']),'yA lost its gA binding.');
ctx2.undoStack().undo();
assert(dstOfPort([mdl '/S'],1)==string([mdl '/O1']),'Output undo did not restore O1.');
assert(dstOfPort([mdl '/S'],2)==string([mdl '/O2']),'Output undo did not restore O2.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="moveInterface"),'MoveInterface is missing from the registry.');
fprintf('test_move_interface: all assertions passed\n');
end

function b=srcOfPort(sub,idx)
ph=get_param(sub,'PortHandles'); l=get_param(ph.Inport(idx),'Line');
b=""; if l<=0, return; end
r=lineRoot(l); sp=get_param(r,'SrcPortHandle');
if isscalar(sp)&&sp>0, b=string(get_param(sp,'Parent')); end
end

function b=dstOfPort(sub,idx)
ph=get_param(sub,'PortHandles'); l=get_param(ph.Outport(idx),'Line');
b=""; if l<=0, return; end
for sg=segments(lineRoot(l))'
    dps=get_param(sg,'DstPortHandle');
    for dp=reshape(dps,1,[])
        if dp>0, b=string(get_param(dp,'Parent')); return; end
    end
end
end

function b=internalSource(blockPath)
ph=get_param(blockPath,'PortHandles'); l=get_param(ph.Inport(1),'Line');
b=""; if l<=0, return; end
r=lineRoot(l); sp=get_param(r,'SrcPortHandle');
if isscalar(sp)&&sp>0, b=string(get_param(sp,'Parent')); end
end

function b=internalSink(blockPath)
ph=get_param(blockPath,'PortHandles'); l=get_param(ph.Inport(1),'Line');
b=""; if l<=0, return; end
r=lineRoot(l); sp=get_param(r,'SrcPortHandle');
if isscalar(sp)&&sp>0, b=string(get_param(sp,'Parent')); end
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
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
