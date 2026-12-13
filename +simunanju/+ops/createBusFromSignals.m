function report=createBusFromSignals(ctx,blocks,opts)
%CREATEBUSFROMSIGNALS Combine selected source signals into one bus.
% For every original destination the action inserts a Bus Selector output and
% reconnects it, so existing topology keeps working. Unconnected signals are
% still added as bus elements. Undo removes creator/selector and restores the
% original direct lines.
% opts.Name  base name for the created blocks (default "Bus")
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Name',"Bus");
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('creator',"",'selector',"",'elements',strings(0,1), ...
    'destinations',0,'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
sys=char(ctx.SystemPath);
handles=resolveHandles(blocks);
if isempty(handles)
    error('simunanju:bus:NoSelection','Select one or more source blocks.');
end
specs=struct('block',{},'port',{},'path',{},'lineName',{},'dests',{});
for k=1:numel(handles)
    h=handles(k);
    if ~strcmp(get_param(h,'Parent'),sys), continue; end
    ph=get_param(h,'PortHandles');
    for p=1:numel(ph.Outport)
        spec=struct('block',h,'port',p,'path',string(getfullname(h)), ...
            'lineName',"",'dests',{struct('path',{},'idx',{},'pts',{},'name',{})});
        l=get_param(ph.Outport(p),'Line');
        if l>0
            root=lineRoot(l); spec.lineName=string(get_param(root,'Name'));
            for sg=segmentsOf(root)'
                if any(get_param(sg,'LineChildren')>0),continue;end
                dps=get_param(sg,'DstPortHandle');
                for dp=reshape(dps,1,[])
                    if dp<=0, continue; end
                    db=get_param(dp,'Parent');
                    idx=find(get_param(db,'PortHandles').Inport==dp,1);
                    if isempty(idx), continue; end
                    if ~isempty(spec.dests)&& ...
                            any([spec.dests.path]==string(db)&[spec.dests.idx]==idx)
                        continue;
                    end
                    spec.dests(end+1)=struct('path',string(db),'idx',idx, ...
                        'pts',get_param(sg,'Points'),'name',string(get_param(sg,'Name')));
                end
            end
        end
        specs(end+1)=spec; %#ok<AGROW>
    end
end
if isempty(specs)
    error('simunanju:bus:NoOutput','The selected blocks have no output ports in this system.');
end
n=numel(specs);
names=strings(n,1);
for k=1:n
    nm=specs(k).lineName;
    if strlength(nm)==0, nm=string(get_param(specs(k).block,'Name')); end
    names(k)=sanitizeElement(nm,k);
end
names=uniqueElements(names);
% Capture positions and delete the original signal trees.
minX=inf; minY=inf; maxX=-inf;
for k=1:n
    p=get_param(specs(k).block,'Position');
    minX=min(minX,p(1)); minY=min(minY,p(2)); maxX=max(maxX,p(3));
end
for k=1:n
    ph=get_param(specs(k).block,'PortHandles');
    l=get_param(ph.Outport(specs(k).port),'Line');
    if l>0, delete_line(lineRoot(l)); end
end
bcName=uniqueBlockName(sys,string(opts.Name)+"_Creator");
bsName=uniqueBlockName(sys,string(opts.Name)+"_Selector");
bcPath=string(sys)+"/"+bcName; bsPath=string(sys)+"/"+bsName;
bcX=maxX+100; bsX=bcX+100; height=max(40,20*n);
try
    add_block('built-in/BusCreator',char(bcPath), ...
        'Position',[bcX minY bcX+40 minY+height],'Inputs',num2str(n));
    add_block('built-in/BusSelector',char(bsPath), ...
        'Position',[bsX minY bsX+40 minY+height]);
    for k=1:n
        lh=add_line(sys,char(relSpec(specs(k).path,specs(k).port,sys)), ...
            char(bcName+"/"+string(k)),'autorouting','on');
        try
            set_param(lh,'Name',char(names(k)));
        catch
        end
    end
    set_param(char(bsPath),'OutputSignals',char(strjoin(names,",")));
    add_line(sys,char(bcName+"/1"),char(bsName+"/1"),'autorouting','on');
    for k=1:n
        for j=1:numel(specs(k).dests)
            d=specs(k).dests(j);
            lh=add_line(sys,char(bsName+"/"+string(k)), ...
                char(relSpec(d.path,d.idx,sys)),'autorouting','on');
            try
                set_param(lh,'Points',d.pts);
            catch
            end
            if strlength(d.name)>0
                try
                    set_param(lh,'Name',char(d.name));
                catch
                end
            end
            report.destinations=report.destinations+1;
        end
    end
catch ME
    try
        if getSimulinkBlockHandle(char(bcPath))>0, delete_block(char(bcPath)); end
    catch
    end
    try
        if getSimulinkBlockHandle(char(bsPath))>0, delete_block(char(bsPath)); end
    catch
    end
    restoreLines(sys,specs);
    rethrow(ME);
end
report.creator=bcPath; report.selector=bsPath; report.elements=names;
try
    ctx.push("创建总线", ...
        @() undoBus(sys,specs,bcPath,bsPath), ...
        @() redoBus(sys,specs,char(bcName),char(bsName)));
catch ME
    undoBus(sys,specs,bcPath,bsPath); rethrow(ME);
end
end

function undoBus(sys,specs,bcPath,bsPath)
removeBusLines(bcPath,bsPath);
try
    if getSimulinkBlockHandle(char(bsPath))>0, delete_block(char(bsPath)); end
catch
end
try
    if getSimulinkBlockHandle(char(bcPath))>0, delete_block(char(bcPath)); end
catch
end
restoreLines(sys,specs);
end

function removeBusLines(bcPath,bsPath)
if getSimulinkBlockHandle(char(bsPath))>0
    ph=get_param(char(bsPath),'PortHandles');
    for p=reshape(ph.Outport,1,[])
        l=get_param(p,'Line');
        if l>0, delete_line(lineRoot(l)); end
    end
end
if getSimulinkBlockHandle(char(bcPath))>0
    ph=get_param(char(bcPath),'PortHandles');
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
end

function seg=leafInto(root,port)
seg=0;
for s=segmentsOf(root)'
    ch=get_param(s,'LineChildren');
    if any(ch>0), continue; end
    if any(get_param(s,'DstPortHandle')==port), seg=s; return; end
end
end

function restoreLines(sys,specs)
for k=1:numel(specs)
    s=specs(k);
    for j=1:numel(s.dests)
        d=s.dests(j);
        lh=add_line(sys,char(relSpec(s.path,s.port,sys)), ...
            char(relSpec(d.path,d.idx,sys)),'autorouting','on');
        if strlength(d.name)>0
            try
                set_param(lh,'Name',char(d.name));
            catch
            end
        elseif strlength(s.lineName)>0
            try
                set_param(lh,'Name',char(s.lineName));
            catch
            end
        end
        try
            set_param(lh,'Points',d.pts);
        catch
        end
    end
end
end

function redoBus(sys,specs,bcName,bsName)
% Recreate the bus structure from the recorded source/destination specs.
n=numel(specs);
bcPath=string(sys)+"/"+string(bcName); bsPath=string(sys)+"/"+string(bsName);
for k=1:n
    ph=get_param(specs(k).block,'PortHandles');
    l=get_param(ph.Outport(specs(k).port),'Line');
    if l>0, delete_line(lineRoot(l)); end
end
minY=inf; maxX=-inf;
for k=1:n
    p=get_param(specs(k).block,'Position');
    minY=min(minY,p(2)); maxX=max(maxX,p(3));
end
names=strings(n,1);
for k=1:n
    nm=specs(k).lineName;
    if strlength(nm)==0, nm=string(get_param(specs(k).block,'Name')); end
    names(k)=sanitizeElement(nm,k);
end
names=uniqueElements(names);
height=max(40,20*n);
add_block('built-in/BusCreator',char(bcPath), ...
    'Position',[maxX+100 minY maxX+140 minY+height],'Inputs',num2str(n));
add_block('built-in/BusSelector',char(bsPath), ...
    'Position',[maxX+200 minY maxX+240 minY+height]);
for k=1:n
    lh=add_line(sys,char(relSpec(specs(k).path,specs(k).port,sys)), ...
        char(string(bcName)+"/"+string(k)),'autorouting','on');
    try
        set_param(lh,'Name',char(names(k)));
    catch
    end
end
set_param(char(bsPath),'OutputSignals',char(strjoin(names,",")));
add_line(sys,char(string(bcName)+"/1"),char(string(bsName)+"/1"),'autorouting','on');
for k=1:n
    for j=1:numel(specs(k).dests)
        d=specs(k).dests(j);
        lh=add_line(sys,char(string(bsName)+"/"+string(k)), ...
            char(relSpec(d.path,d.idx,sys)),'autorouting','on');
        try
            set_param(lh,'Points',d.pts);
        catch
        end
    end
end
end

function names=uniqueElements(names)
seen=strings(0,1);
for k=1:numel(names)
    base=names(k); n=1;
    while any(seen==names(k))
        names(k)=base+"_"+string(n); n=n+1;
    end
    seen(end+1,1)=names(k); %#ok<AGROW>
end
end

function nm=sanitizeElement(nm,k)
nm=replace(strtrim(string(nm)),",","_");
nm=replace(nm,"/","_");
if strlength(nm)==0, nm="signal"+string(k); end
end

function name=uniqueBlockName(sys,base)
name=base; n=1;
while getSimulinkBlockHandle(string(sys)+"/"+name)>0
    name=base+"_"+string(n); n=n+1;
end
end

function handles=resolveHandles(blocks)
handles=zeros(0,1);
if isempty(blocks), return; end
items=blocks; if ~iscell(items), items=num2cell(items); end
for k=1:numel(items)
    b=items{k};
    if isnumeric(b), h=double(b);
    elseif ischar(b)||isstring(b)
        h=getSimulinkBlockHandle(char(b));
        if h<=0, h=get_param(char(b),'Handle'); end
    else, continue
    end
    if ishandle(h)&&h>0, handles(end+1,1)=h; end %#ok<AGROW>
end
handles=unique(handles,'stable');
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
