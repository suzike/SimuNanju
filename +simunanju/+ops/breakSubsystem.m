function report=breakSubsystem(ctx,blocks,opts)
%BREAKSUBSYSTEM Expand one subsystem into its parent system.
% Undo wraps the same content blocks again, restores the subsystem position,
% cosmetic properties, internal block positions, and the original port order
% and names. Annotations inside the subsystem are not recreated.
arguments
    ctx
    blocks
    opts (1,1) struct = struct() %#ok<INUSA>
end
report=struct('expanded',"",'blocks',strings(0,1),'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
handles=resolveHandles(blocks);
if numel(handles)~=1
    error('simunanju:break:Selection','Select exactly one subsystem block.');
end
h=handles(1);
if ~strcmp(get_param(h,'BlockType'),'SubSystem')
    error('simunanju:break:NotSubsystem','The selected block is not a subsystem.');
end
try
    masked=get_param(h,'Mask');
catch
    masked='off';
end
if strcmp(masked,'on')
    error('simunanju:break:Masked','Masked subsystems are not supported by Break Subsystem.');
end
path=string(getfullname(h)); parent=string(get_param(h,'Parent'));
snap=struct();
snap.path=path; snap.parent=parent; snap.name=string(get_param(h,'Name'));
snap.pos=get_param(h,'Position'); snap.props=captureProps(h);
content=find_system(char(path),'SearchDepth',1,'Type','Block');
content=content(~strcmp(content,char(path)));
inPorts=find_system(char(path),'SearchDepth',1,'Type','Block','BlockType','Inport');
outPorts=find_system(char(path),'SearchDepth',1,'Type','Block','BlockType','Outport');
if ischar(inPorts), inPorts={inPorts}; end
if ischar(outPorts), outPorts={outPorts}; end
snap.inEntries=portEntries(inPorts,"in");
snap.outEntries=portEntries(outPorts,"out");
% Content blocks excluding virtual port blocks; snapshot exact positions.
keep=strings(0,1);
for k=1:numel(content)
    if any(strcmp(content{k},[inPorts;outPorts])), continue; end
    keep(end+1,1)=string(content{k}); %#ok<AGROW>
end
if isempty(keep)
    error('simunanju:break:Empty','The subsystem has no content blocks to expand.');
end
snap.contentPaths=keep;
snap.contentPos=zeros(numel(keep),4);
for k=1:numel(keep), snap.contentPos(k,:)=get_param(char(keep(k)),'Position'); end
handlesKeep=zeros(numel(keep),1);
for k=1:numel(keep), handlesKeep(k)=get_param(char(keep(k)),'Handle'); end
snap.contentHandles=handlesKeep;
try
    Simulink.BlockDiagram.expandSubsystem(char(path),'CreateArea','off');
catch ME
    error('simunanju:break:ExpandFailed','expandSubsystem failed: %s',ME.message);
end
report.expanded=path; report.blocks=keep;
try
    ctx.push("打散子系统", ...
        @() recreateSubsystem(snap), ...
        @() Simulink.BlockDiagram.expandSubsystem(char(parent+"/"+snap.name),'CreateArea','off'));
catch ME
    recreateSubsystem(snap); rethrow(ME);
end
end

function entries=portEntries(ports,direction)
entries=struct('name',{},'port',{},'sig',{},'pos',{});
for k=1:numel(ports)
    p=ports{k};
    nm=string(get_param(p,'Name'));
    num=str2double(get_param(p,'Port'));
    entries(end+1)=struct('name',nm,'port',num, ...
        'sig',portSignature(p,direction),'pos',get_param(p,'Position'));
end
end

function sig=portSignature(portBlock,direction)
% A stable key independent of the virtual-port block itself: the set of real
% ports on the other side of the port block.
if strcmp(direction,"in")
    ph=get_param(portBlock,'PortHandles');
    l=get_param(ph.Outport(1),'Line');
    keys=strings(0,1);
    if l>0
        for sg=segmentsOf(lineRoot(l))'
            dps=get_param(sg,'DstPortHandle');
            for dp=reshape(dps,1,[])
                if dp>0
                    db=get_param(dp,'Parent');
                    idx=find(get_param(db,'PortHandles').Inport==dp,1);
                    if ~isempty(idx), keys(end+1,1)=parseKey(db,idx); end %#ok<AGROW>
                end
            end
        end
    end
else
    ph=get_param(portBlock,'PortHandles');
    l=get_param(ph.Inport(1),'Line');
    keys=strings(0,1);
    if l>0
        sp=get_param(lineRoot(l),'SrcPortHandle');
        if isscalar(sp)&&sp>0
            sb=get_param(sp,'Parent');
            idx=find(get_param(sb,'PortHandles').Outport==sp,1);
            if ~isempty(idx), keys=parseKey(sb,idx); end
        end
    end
end
keys=unique(keys,'stable');
sig=strjoin(sort(keys),'|');
end

function k=parseKey(blockPath,idx)
k=string(blockPath)+"/"+string(idx);
end

function recreateSubsystem(snap)
handles=snap.contentHandles;
valid=arrayfun(@(h) ishandle(h)&&h>0,handles);
if ~all(valid)
    error('simunanju:break:ContentGone','Some subsystem content no longer exists.');
end
Simulink.BlockDiagram.createSubsystem(handles,'Name',char(snap.name),'MakeNameUnique','off');
sub=char(snap.parent+"/"+snap.name);
if getSimulinkBlockHandle(sub)<=0
    error('simunanju:break:RecreateFailed','Could not recreate the subsystem.');
end
set_param(sub,'Position',snap.pos);
applyProps(sub,snap.props);
for k=1:numel(handles)
    if ishandle(handles(k))
        set_param(handles(k),'Position',snap.contentPos(k,:));
    end
end
reorderPorts(sub,"Inport",snap.inEntries,snap);
reorderPorts(sub,"Outport",snap.outEntries,snap);
% Port changes can make Simulink grow the subsystem bounds; restore last.
set_param(sub,'Position',snap.pos);
% Setting Position can normalize port numbers; re-apply the original order.
renumberOnly(sub,"Inport",snap.inEntries);
renumberOnly(sub,"Outport",snap.outEntries);
end

function renumberOnly(sub,type,entries)
paths=find_system(sub,'SearchDepth',1,'Type','Block','BlockType',type);
if ischar(paths), paths={paths}; end
if isempty(paths), return; end
ports=zeros(numel(paths),1);
for k=1:numel(paths), ports(k)=get_param(paths{k},'Handle'); end
dir="in"; if strcmp(type,'Outport'), dir="out"; end
target=zeros(numel(ports),1);
for k=1:numel(ports)
    sig=portSignature(ports(k),dir);
    idx=find([entries.sig]==sig,1);
    if ~isempty(idx), target(k)=entries(idx).port; end
end
cur=zeros(numel(ports),1);
for k=1:numel(ports), cur(k)=str2double(get_param(ports(k),'Port')); end
for p=1:numel(ports)
    k=find(target==p,1);
    if isempty(k)||cur(k)==p, continue; end
    try
        set_param(ports(k),'Port',num2str(p));
    catch
    end
    for j=1:numel(ports), cur(j)=str2double(get_param(ports(j),'Port')); end
end
end

function reorderPorts(sub,type,entries,snap) %#ok<INUSD>
portPaths=find_system(sub,'SearchDepth',1,'Type','Block','BlockType',type);
if ischar(portPaths), portPaths={portPaths}; end
if isempty(portPaths), return; end
ports=zeros(numel(portPaths),1);
for k=1:numel(portPaths), ports(k)=get_param(portPaths{k},'Handle'); end
dir="in";
if strcmp(type,'Outport'), dir="out"; end
% Match each new port block to the original entry by its real-port signature.
target=zeros(numel(ports),1); names=strings(numel(ports),1);
positions=zeros(numel(ports),4);
for k=1:numel(ports)
    sig=portSignature(ports(k),dir);
    idx=find([entries.sig]==sig,1);
    if isempty(idx), target(k)=0; continue; end
    target(k)=entries(idx).port; names(k)=entries(idx).name;
    positions(k,:)=entries(idx).pos;
end
% Names and positions first: both can make Simulink renumber by geometry.
for k=1:numel(ports)
    if strlength(names(k))>0
        try
            set_param(ports(k),'Name',char(names(k)));
        catch
        end
    end
    if target(k)>0
        try
            set_param(ports(k),'Position',positions(k,:));
        catch
        end
    end
end
% Setting Port inserts the block at that position and shifts the others.
% Fill positions 1..N in order so already-fixed ports (all with larger
% targets) are never disturbed.
cur=zeros(numel(ports),1);
for k=1:numel(ports), cur(k)=str2double(get_param(ports(k),'Port')); end
for p=1:numel(ports)
    k=find(target==p,1);
    if isempty(k)||cur(k)==p, continue; end
    try
        set_param(ports(k),'Port',num2str(p));
    catch
    end
    for j=1:numel(ports), cur(j)=str2double(get_param(ports(j),'Port')); end
end
end

function props=captureProps(h)
props=struct(); names={'BackgroundColor','ForegroundColor','ShowName', ...
    'DropShadow','Orientation','NamePlacement','AttributesFormatString','Description'};
for k=1:numel(names)
    try
        props.(names{k})=get_param(h,names{k});
    catch
    end
end
end

function applyProps(h,props)
f=fieldnames(props);
for k=1:numel(f)
    try
        set_param(h,f{k},props.(f{k}));
    catch
    end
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
