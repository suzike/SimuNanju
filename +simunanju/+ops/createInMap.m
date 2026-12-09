function report=createInMap(ctx,blocks,opts)
%CREATEINMAP Build an InMap subsystem for each bus input of a subsystem.
% A bus input is recognized when its internal consumers are Bus Selectors.
% The InMap contains an Inport, a Bus Selector with the actually used bus
% elements, a Bus Creator and an Outport. The original bus line is rerouted
% through the InMap; undo removes it and restores the original line.
arguments
    ctx
    blocks
    opts (1,1) struct = struct() %#ok<INUSA>
end
report=struct('subsystem',"",'created',strings(0,1),'ports',strings(0,1), ...
    'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
h=oneHandle(blocks);
if ~strcmp(get_param(h,'BlockType'),'SubSystem')
    error('simunanju:inmap:NotSubsystem','Select a subsystem block.');
end
S=char(getfullname(h));
inports=find_system(S,'SearchDepth',1,'Type','Block','BlockType','Inport');
if ischar(inports), inports={inports}; end
report.subsystem=string(S);
specs=struct('inport',{},'name',{},'used',{},'dests',{},'inMap',{},'pos',{});
for k=1:numel(inports)
    ip=inports{k};
    ph=get_param(ip,'PortHandles');
    if isempty(ph.Outport), continue; end
    l=get_param(ph.Outport(1),'Line');
    if l<=0, continue; end
    root=lineRoot(l);
    dests=struct('path',{},'idx',{},'pts',{},'name',{});
    for sg=segmentsOf(root)'
        dps=get_param(sg,'DstPortHandle');
        for dp=reshape(dps,1,[])
            if dp<=0, continue; end
            db=get_param(dp,'Parent');
            idx=find(get_param(db,'PortHandles').Inport==dp,1);
            if isempty(idx), continue; end
            if ~isempty(dests)&&any([dests.path]==string(db)&[dests.idx]==idx), continue; end
            dests(end+1)=struct('path',string(db),'idx',idx, ...
                'pts',get_param(sg,'Points'),'name',string(get_param(sg,'Name')));
        end
    end
    [used,wholeBus]=collectUsed(root,strings(0,1));
    if wholeBus||isempty(dests)||isempty(used), continue; end
    used=unique(used,'stable');
    nm=string(get_param(ip,'Name'));
    specs(end+1)=struct('inport',string(ip),'name',nm,'used',used, ...
        'dests',dests,'inMap',"",'pos',get_param(ip,'Position'));
end
if isempty(specs)
    report.created=strings(0,1); return;
end
try
    for k=1:numel(specs)
        specs=createOne(S,specs,k);
        report.created(end+1,1)=specs(k).inMap; %#ok<AGROW>
        report.ports(end+1,1)=specs(k).name; %#ok<AGROW>
    end
catch ME
    undoSeveral(S,specs);
    rethrow(ME);
end
try
    ctx.push("创建 InMap", ...
        @() undoSeveral(S,specs), ...
        @() redoSeveral(S,specs));
catch ME
    undoSeveral(S,specs); rethrow(ME);
end
end

function specs=createOne(S,specs,k)
ip=char(specs(k).inport); used=specs(k).used;
ph=get_param(ip,'PortHandles'); l=get_param(ph.Outport(1),'Line');
root=lineRoot(l);
base="InMap_"+specs(k).name;
name=uniqueBlockName(S,base);
im=string(S)+"/"+name;
pos=specs(k).pos;
add_block('built-in/SubSystem',char(im), ...
    'Position',[pos(3)+80 pos(2) pos(3)+160 pos(2)+60]);
lines=find_system(char(im),'FindAll','on','Type','line');
if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=char(im+"/"+string(b{1})); if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',char(im+"/bus_in"),'Position',[20 40 50 54]);
add_block('built-in/BusSelector',char(im+"/BusSel"),'Position',[100 20 140 100]);
add_block('built-in/BusCreator',char(im+"/BusCre"),'Position',[200 20 240 100], ...
    'Inputs',num2str(numel(used)));
add_block('built-in/Outport',char(im+"/bus_out"),'Position',[320 40 350 54]);
set_param(char(im+"/BusSel"),'OutputSignals',char(strjoin(used,",")));
add_line(char(im),'bus_in/1','BusSel/1');
for j=1:numel(used)
    add_line(char(im),char("BusSel/"+string(j)),char("BusCre/"+string(j)));
end
add_line(char(im),'BusCre/1','bus_out/1');
% Reroute the original bus net through the InMap.
delete_line(root);
add_line(S,char(relSpec(ip,1,S)),char(name+"/1"),'autorouting','on');
for q=1:numel(specs(k).dests)
    d=specs(k).dests(q);
    lh=add_line(S,char(name+"/1"),char(relSpec(d.path,d.idx,S)),'autorouting','on');
    if strlength(d.name)>0
        try
            set_param(lh,'Name',char(d.name));
        catch
        end
    end
    try
        set_param(lh,'Points',d.pts);
    catch
    end
end
specs(k).inMap=im;
end

function undoSeveral(S,specs)
for k=numel(specs):-1:1
    im=specs(k).inMap;
    if strlength(im)==0, continue; end
    removeExternal(im);
    try
        if getSimulinkBlockHandle(char(im))>0, delete_block(char(im)); end
    catch
    end
    ip=char(specs(k).inport);
    if getSimulinkBlockHandle(ip)<=0, continue; end
    ph=get_param(ip,'PortHandles');
    if get_param(ph.Outport(1),'Line')>0, delete_line(lineRoot(get_param(ph.Outport(1),'Line'))); end
    for q=1:numel(specs(k).dests)
        d=specs(k).dests(q);
        lh=add_line(S,char(relSpec(ip,1,S)),char(relSpec(d.path,d.idx,S)),'autorouting','on');
        if strlength(d.name)>0
            try
                set_param(lh,'Name',char(d.name));
            catch
            end
        end
        try
            set_param(lh,'Points',d.pts);
        catch
        end
    end
    specs(k).inMap="";
end
end

function redoSeveral(S,specs)
for k=1:numel(specs)
    specs=createOne(S,specs,k);
end
end

function removeExternal(im)
h=getSimulinkBlockHandle(char(im));
if h<=0, return; end
ph=get_param(h,'PortHandles');
for p=reshape(ph.Inport,1,[])
    l=get_param(p,'Line');
    if l<=0, continue; end
    seg=leafInto(lineRoot(l),p);
    if seg>0, delete_line(seg); end
end
for p=reshape(ph.Outport,1,[])
    l=get_param(p,'Line');
    if l>0, delete_line(lineRoot(l)); end
end
end

function [used,whole]=collectUsed(root,visited)
used=strings(0,1); whole=false;
if any(visited==string(root)), return; end
visited(end+1,1)=string(root);
for sg=segmentsOf(root)'
    dps=get_param(sg,'DstPortHandle');
    for dp=reshape(dps,1,[])
        if dp<=0, continue; end
        db=get_param(dp,'Parent');
        bt=get_param(db,'BlockType');
        idx=find(get_param(db,'PortHandles').Inport==dp,1);
        if isempty(idx), continue; end
        switch bt
            case 'BusSelector'
                sig=splitSignals(string(get_param(db,'OutputSignals')));
                if isempty(sig), whole=true; return; end
                used=[used;sig];
            case 'SubSystem'
                if isBoundarySub(db), whole=true; return; end
                ins=find_system(db,'SearchDepth',1,'Type','Block','BlockType','Inport');
                if ischar(ins), ins={ins}; end
                ip="";
                for k=1:numel(ins)
                    if str2double(get_param(ins{k},'Port'))==idx
                        ip=string(ins{k}); break;
                    end
                end
                if strlength(ip)==0, whole=true; return; end
                ph=get_param(char(ip),'PortHandles');
                l=get_param(ph.Outport(1),'Line');
                if l<=0, whole=true; return; end
                [u,w]=collectUsed(lineRoot(l),visited);
                if w, whole=true; return; end
                used=[used;u];
            otherwise
                whole=true; return;
        end
    end
end
used=unique(used,'stable');
end

function tf=isBoundarySub(h)
tf=false;
try
    ls=string(get_param(h,'LinkStatus'));
catch
    ls="none";
end
if strlength(ls)>0&&ls~="none", tf=true; return; end
try
    vc=string(get_param(h,'VariantControl'));
    if strlength(vc)>0, tf=true; end
catch
end
end

function signals=splitSignals(text)
parts=strtrim(split(text,","));
signals=parts(strlength(parts)>0);
end

function name=uniqueBlockName(sys,base)
name=base; n=1;
while getSimulinkBlockHandle(string(sys)+"/"+name)>0
    name=base+"_"+string(n); n=n+1;
end
end

function h=oneHandle(blocks)
if isempty(blocks), error('simunanju:inmap:NoSelection','Select a subsystem.'); end
if iscell(blocks), b=blocks{1}; else, b=blocks(1); end
if isnumeric(b), h=double(b); else, h=get_param(char(b),'Handle'); end
end

function s=relSpec(blockPath,idx,sys)
b=string(blockPath); prefix=string(sys)+"/";
if startsWith(b,prefix), b=extractAfter(b,strlength(prefix)); end
s=b+"/"+string(idx);
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end

function seg=leafInto(root,port)
seg=0;
for s=segmentsOf(root)'
    ch=get_param(s,'LineChildren');
    if any(ch>0), continue; end
    if any(get_param(s,'DstPortHandle')==port), seg=s; return; end
end
end

function segs=segmentsOf(root)
segs=root; todo=root;
while ~isempty(todo)
    s=todo(1); todo(1)=[];
    ch=get_param(s,'LineChildren'); ch=ch(ch>0);
    segs=[segs;ch(:)];
    todo=[todo;ch(:)];
end
segs=unique(segs,'stable');
end
