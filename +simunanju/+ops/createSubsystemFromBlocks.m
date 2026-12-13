function report=createSubsystemFromBlocks(ctx,blocks,opts)
%CREATESUBSYSTEMFROMBLOCKS Wrap selected blocks/lines into a new subsystem.
% Uses Simulink.BlockDiagram.createSubsystem, then names the new subsystem
% ports after the connected signal labels (falling back to the connected port
% block names). Undo expands the subsystem again, which restores the original
% block positions, lines and ports exactly.
% opts.Name  desired subsystem name (default "Subsystem", made unique)
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Name',"Subsystem");
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('created',"",'inPorts',strings(0,1),'outPorts',strings(0,1), ...
    'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
handles=resolveHandles(blocks);
if isempty(handles)
    error('simunanju:subsystem:NoSelection','Select at least one block.');
end
parent=get_param(handles(1),'Parent');
for k=2:numel(handles)
    if ~strcmp(get_param(handles(k),'Parent'),parent)
        error('simunanju:subsystem:DifferentSystems', ...
            'All selected blocks must be in the same system.');
    end
end
name=uniqueName(parent,string(opts.Name));
% Capture boundary connections before the blocks move.
inSpecs=boundaryInputs(handles); outSpecs=boundaryOutputs(handles);
before=struct('paths',{cellfun(@(h) string(getfullname(h)),num2cell(handles), ...
    'UniformOutput',false)},'pos',zeros(numel(handles),4));
for k=1:numel(handles), before.pos(k,:)=get_param(handles(k),'Position'); end
% Capture annotations overlapping the selection bounding box.
bbox=[min(before.pos(:,1)) min(before.pos(:,2)) max(before.pos(:,3)) max(before.pos(:,4))];
anns=captureOverlappingAnnotations(parent,bbox);
before.wiring=captureWiring(parent);
try
    Simulink.BlockDiagram.createSubsystem(handles,'Name',char(name),'MakeNameUnique','off');
catch ME
    error('simunanju:subsystem:CreateFailed','createSubsystem failed: %s',ME.message);
end
sub=[parent '/' char(name)];
if getSimulinkBlockHandle(sub)<=0
    cand=find_system(parent,'SearchDepth',1,'Type','Block','BlockType','SubSystem');
    sub="";
    for k=1:numel(cand)
        if any(strcmp(get_param(cand{k},'Name'),char(name))), sub=cand{k}; break; end
    end
end
if isempty(sub)||getSimulinkBlockHandle(sub)<=0
    error('simunanju:subsystem:NotFound','The new subsystem block was not found.');
end
report.created=string(sub);
report.inPorts=namePorts(sub,"in",inSpecs,outSpecs);
report.outPorts=namePorts(sub,"out",inSpecs,outSpecs);
% Move overlapping annotations into the new subsystem.
moveAnnotationsInto(anns,sub,bbox);
try
    after=captureWiring(parent);
    ctx.push("创建子系统", ...
        @() expandBack(sub,before), ...
        @() recreate(parent,char(name),before,inSpecs,outSpecs,after));
catch ME
    expandBack(sub,before); rethrow(ME);
end
end

function specs=boundaryInputs(handles)
% External sources feeding the selected blocks (signal labels for port names).
specs=struct('key',{},'name',{});
blocks=cellfun(@(h) getfullname(h),num2cell(handles),'UniformOutput',false);
for k=1:numel(handles)
    ph=get_param(handles(k),'PortHandles');
    for p=reshape(ph.Inport,1,[])
        l=get_param(p,'Line');
        if l<=0, continue; end
        root=lineRoot(l);
        sp=get_param(root,'SrcPortHandle');
        if ~isscalar(sp)||sp<=0, continue; end
        spParent=get_param(sp,'Parent');
        if any(strcmp(spParent,blocks)), continue; end
        nm=string(get_param(root,'Name'));
        if strlength(nm)==0, nm=string(get_param(spParent,'Name')); end
        specs(end+1)=struct('key',portKey(spParent,spIndex(spParent,sp)),'name',nm); %#ok<AGROW>
    end
end
specs=dedupeSpecs(specs);
end

function specs=boundaryOutputs(handles)
specs=struct('key',{},'name',{});
blocks=cellfun(@(h) getfullname(h),num2cell(handles),'UniformOutput',false);
for k=1:numel(handles)
    ph=get_param(handles(k),'PortHandles');
    for p=reshape(ph.Outport,1,[])
        l=get_param(p,'Line');
        if l<=0, continue; end
        root=lineRoot(l);
        for sg=segmentsOf(root)'
            dps=get_param(sg,'DstPortHandle');
            for dp=reshape(dps,1,[])
                if dp<=0, continue; end
                db=get_param(dp,'Parent');
                if any(strcmp(db,blocks)), continue; end
                nm=string(get_param(sg,'Name'));
                if strlength(nm)==0, nm=string(get_param(db,'Name')); end
                specs(end+1)=struct('key',portKey(db,destIndex(db,dp)),'name',nm); %#ok<AGROW>
            end
        end
    end
end
specs=dedupeSpecs(specs);
end

function specs=dedupeSpecs(specs)
if isempty(specs), return; end
[~,ia]=unique([specs.key],'stable'); specs=specs(ia);
end

function names=namePorts(sub,direction,inSpecs,outSpecs)
% Name the Inport/Outport blocks of the new subsystem. Mapping is by external
% connection key; unmatched ports fall back to the connected block name.
if nargin<4, outSpecs=struct('key',{},'name',{}); end
if nargin<3, inSpecs=outSpecs; end
if strcmp(direction,"in")
    ports=portBlocks(sub,'Inport'); specs=inSpecs; extPorts=get_param(sub,'PortHandles').Inport;
else
    ports=portBlocks(sub,'Outport'); specs=outSpecs; extPorts=get_param(sub,'PortHandles').Outport;
end
names=strings(0,1); used=strings(0,1);
allBlocks=find_system(sub,'SearchDepth',1,'Type','Block'); allBlocks=allBlocks(~strcmp(allBlocks,sub));
for k=1:numel(allBlocks)
    if ~any(strcmp(allBlocks{k},ports)), used(end+1,1)=string(get_param(allBlocks{k},'Name')); end %#ok<AGROW>
end
for k=1:numel(ports)
    nm="";
    if k<=numel(extPorts)
        key=externalKey(extPorts(k),direction);
        if ~isempty(specs)
            idx=find([specs.key]==key,1);
            if ~isempty(idx), nm=specs(idx).name; end
        end
        if strlength(nm)==0
            if strcmp(direction,"in")
                nm=externalSourceName(extPorts(k));
            else
                nm=externalDestName(extPorts(k));
            end
        end
    end
    nm=sanitizeName(nm,k);
    nm=uniqueIn(nm,used);
    used(end+1,1)=nm; %#ok<AGROW>
    try
        set_param(ports{k},'Name',char(nm));
    catch
    end
    names(end+1,1)=nm; %#ok<AGROW>
end
end

function ports=portBlocks(sub,type)
ports=find_system(sub,'SearchDepth',1,'Type','Block','BlockType',type);
if ischar(ports), ports={ports}; end
if isempty(ports), return; end
nums=zeros(numel(ports),1);
for k=1:numel(ports), nums(k)=str2double(get_param(ports{k},'Port')); end
[~,order]=sort(nums); ports=ports(order);
end

function nm=externalSourceName(port)
nm="";
l=get_param(port,'Line');
if l<=0, return; end
root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
if isscalar(sp)&&sp>0, nm=string(get_param(get_param(sp,'Parent'),'Name')); end
end

function nm=externalDestName(port)
nm="";
l=get_param(port,'Line');
if l<=0, return; end
root=lineRoot(l);
for sg=segmentsOf(root)'
    dps=get_param(sg,'DstPortHandle');
    for dp=reshape(dps,1,[])
        if dp>0, nm=string(get_param(get_param(dp,'Parent'),'Name')); return; end
    end
end
end

function key=externalKey(port,direction)
key="";
l=get_param(port,'Line');
if l<=0, return; end
root=lineRoot(l);
if strcmp(direction,"in")
    sp=get_param(root,'SrcPortHandle');
    if isscalar(sp)&&sp>0
        key=portKey(get_param(sp,'Parent'),spIndex(get_param(sp,'Parent'),sp));
    end
else
    for sg=segmentsOf(root)'
        dps=get_param(sg,'DstPortHandle');
        for dp=reshape(dps,1,[])
            if dp>0
                db=get_param(dp,'Parent');
                key=portKey(db,destIndex(db,dp)); return;
            end
        end
    end
end
end

function k=portKey(blockPath,idx)
k=string(blockPath)+"/"+string(idx);
end

function idx=spIndex(blockPath,port)
idx=find(get_param(blockPath,'PortHandles').Outport==port,1);
if isempty(idx), idx=1; end
end

function idx=destIndex(blockPath,port)
idx=find(get_param(blockPath,'PortHandles').Inport==port,1);
if isempty(idx), idx=1; end
end

function nm=sanitizeName(nm,fallback)
nm=replace(string(nm),"/","_");
nm=strtrim(nm);
if strlength(nm)==0||nm=="", nm="Port"+string(fallback); end
end

function nm=uniqueIn(nm,used)
base=nm; n=1;
while any(used==nm)
    nm=base+"_"+string(n); n=n+1;
end
end

function name=uniqueName(parent,base)
if strlength(base)==0, base="Subsystem"; end
name=base; n=1;
while getSimulinkBlockHandle(parent+"/"+name)>0
    name=base+"_"+string(n); n=n+1;
end
end

function expandBack(sub,before)
expandGroupBack(sub,before.wiring);
end

function recreate(parent,name,before,inSpecs,outSpecs,after)
paths=before.paths; handles=zeros(numel(paths),1);
for k=1:numel(paths), handles(k)=get_param(char(paths{k}),'Handle'); end
Simulink.BlockDiagram.createSubsystem(handles,'Name',name,'MakeNameUnique','off');
sub=parent+"/"+string(name);
try
    namePorts(char(sub),"in",inSpecs,outSpecs);
    namePorts(char(sub),"out",inSpecs,outSpecs);
    restoreWiring(after);
catch err
    expandBack(sub,before);rethrow(err);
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

function anns=captureOverlappingAnnotations(parent,bbox)
handles=find_system(char(parent),'SearchDepth',1,'FindAll','on','Type','annotation');
if ischar(handles), handles={handles}; elseif ~iscell(handles), handles=num2cell(handles); end
anns=struct('text',{},'pos',{},'handle',{});
for k=1:numel(handles)
    h=handles{k};
    pos=get_param(h,'Position');
    % Annotation position is [x y]; check if within expanded bbox.
    if pos(1)>=bbox(1)-20&&pos(1)<=bbox(3)+20&&pos(2)>=bbox(2)-20&&pos(2)<=bbox(4)+20
        anns(end+1)=struct('text',string(get_param(h,'Text')),'pos',pos,'handle',h); %#ok<AGROW>
    end
end
end

function moveAnnotationsInto(anns,sub,bbox)
if isempty(anns), return; end

for k=1:numel(anns)
    a=anns(k);
    % Adjust position relative to subsystem interior.
    relPos=[a.pos(1)-bbox(1)+20, a.pos(2)-bbox(2)+20];
    try
        Simulink.Annotation(char(sub)+"/ann_"+string(k),'Text',char(a.text),'Position',relPos);
    catch
    end
    try
        delete(a.handle);
    catch
    end
end
end
