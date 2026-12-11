function report=mergeSubsystems(ctx,blocks,opts)
%MERGESUBSYSTEMS Merge one subsystem into another subsystem in the same parent.
% The source contents are copied through a temporary model, expanded inside the
% target, and the source block is removed. External parent connections are
% reattached to the corresponding new target ports. Undo restores the source
% contents, ports and external lines from the temporary snapshot.
% opts.IntoIndex  1 = merge the second into the first (default), 2 = reverse
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('IntoIndex',1);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('target',"",'source',"",'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
handles=resolveHandles(blocks);
if numel(handles)~=2
    error('simunanju:merge:Selection','Select exactly two subsystems.');
end
for k=1:2
    if ~strcmp(get_param(handles(k),'BlockType'),'SubSystem')
        error('simunanju:merge:NotSubsystem','Both selected blocks must be subsystems.');
    end
end
if ~strcmp(get_param(handles(1),'Parent'),get_param(handles(2),'Parent'))
    error('simunanju:merge:Parent','Both subsystems must share the same parent.');
end
if opts.IntoIndex==2, keep=2; src=1; else, keep=1; src=2; end
targetH=handles(keep); sourceH=handles(src);
target=string(getfullname(targetH)); source=string(getfullname(sourceH));
sys=string(get_param(sourceH,'Parent'));
targetIn=portNames(targetH,"Inport"); targetOut=portNames(targetH,"Outport");
sourceIn=portNames(sourceH,"Inport"); sourceOut=portNames(sourceH,"Outport");
% Auto-rename conflicting source ports instead of rejecting.
renames=struct('old',{},'new',{});
for k=1:numel(sourceIn)
    if any(targetIn==sourceIn(k))
        nn=uniquePortName(sourceH,sourceIn(k)+"_m");
        set_param(char(source+"/"+sourceIn(k)),'Name',char(nn));
        renames(end+1)=struct('old',sourceIn(k),'new',nn); %#ok<AGROW>
        sourceIn(k)=nn;
    end
end
for k=1:numel(sourceOut)
    if any(targetOut==sourceOut(k))
        nn=uniquePortName(sourceH,sourceOut(k)+"_m");
        set_param(char(source+"/"+sourceOut(k)),'Name',char(nn));
        renames(end+1)=struct('old',sourceOut(k),'new',nn); %#ok<AGROW>
        sourceOut(k)=nn;
    end
end
snap=snapshotSubsystem(sourceH);
snap.targetAnns=annotationEntries(target);
snap.portRenames=renames;
targetContent=directBlockNames(target);
% Auto-rename conflicting source content blocks.
blockRenames=struct('old',{},'new',{});
for k=1:numel(snap.blockNames)
    if any(targetContent==snap.blockNames(k))
        nn=uniqueBlockNameIn(source,snap.blockNames(k)+"_m");
        set_param(char(source+"/"+snap.blockNames(k)),'Name',char(nn));
        blockRenames(end+1)=struct('old',snap.blockNames(k),'new',nn); %#ok<AGROW>
        snap.blockNames(k)=nn;
    end
end
snap.blockRenames=blockRenames;
ext=captureExternal(sourceH,sourceIn,sourceOut);
ext.sourceIn=sourceIn; ext.sourceOut=sourceOut;
try
    mergeInto(target,source,snap,ext,sys);
catch ME
    restoreSource(source,snap,ext,sys);
    rethrow(ME);
end
report.target=target; report.source=source;
try
    ctx.push("合并子系统", ...
        @() restoreSource(source,snap,ext,sys), ...
        @() mergeInto(target,source,snap,ext,sys));
catch ME
    restoreSource(source,snap,ext,sys); rethrow(ME);
end
end

function mergeInto(target,source,snap,ext,sys)
% Expand the source contents inside target, then delete the source block.
tmp=loadSnapshot(snap);
T=target+"/MergeTemp";
deleteIfExists(T);
add_block('built-in/SubSystem',char(T),'Position',[40 40 140 140]);
try
    Simulink.BlockDiagram.copyContentsToSubsystem(char(tmp),char(T));
    Simulink.BlockDiagram.expandSubsystem(char(T),'CreateArea','off');
    rebuildPorts(tmp,target,snap);
catch ME
    closeIfLoaded(tmp);
    rethrow(ME);
end
closeIfLoaded(tmp);
removeExternalLines(source,ext,{});
try
    delete_block(char(source));
catch
end
rewireToTarget(target,source,ext,sys);
end

function restoreSource(source,snap,ext,sys)
% Remove the copied content from the target, recreate the source, and restore
% its original external connections.
% The source block is gone on the forward path; find the target from report is
% not available here, so the caller passes source path and the target is the
% sibling that still exists. We reconstruct from the snapshot's parent and the
% two possible subsystem names.
if getSimulinkBlockHandle(char(source))>0
    % Already restored.
    return
end
preSys=simunanju.ops.orphanLines(sys);
preRoot=simunanju.ops.orphanLines(bdroot(sys));
target=findSiblingTarget(source,snap);
if strlength(target)==0
    error('simunanju:merge:UndoTarget','Cannot locate the merged target subsystem.');
end
% Remove copied source annotations, then copied content/ports.
removeCopiedAnnotations(target,snap);
removeAddedPortLines(target,snap);
for k=1:numel(snap.blockNames)
    p=target+"/"+snap.blockNames(k);
    if getSimulinkBlockHandle(char(p))>0, delete_block(char(p)); end
end
for k=1:numel(snap.inNames)
    p=target+"/"+snap.inNames(k);
    if getSimulinkBlockHandle(char(p))>0, delete_block(char(p)); end
end
for k=1:numel(snap.outNames)
    p=target+"/"+snap.outNames(k);
    if getSimulinkBlockHandle(char(p))>0, delete_block(char(p)); end
end
% Recreate the source with its original contents.
add_block('built-in/SubSystem',char(source),'Position',snap.pos);
tmp=loadSnapshot(snap);
try
    Simulink.BlockDiagram.copyContentsToSubsystem(char(tmp),char(source));
    rebuildPorts(tmp,string(source),snap);
catch ME
    closeIfLoaded(tmp); rethrow(ME);
end
closeIfLoaded(tmp);
applyProps(source,snap.props);
rewireFromSource(source,ext,sys);
% Restore original names that were auto-renamed before merging.
if isfield(snap,'portRenames')
    for k=1:numel(snap.portRenames)
        p=source+"/"+snap.portRenames(k).new;
        if getSimulinkBlockHandle(char(p))>0
            try
                set_param(char(p),'Name',char(snap.portRenames(k).old));
            catch
            end
        end
    end
end
if isfield(snap,'blockRenames')
    for k=1:numel(snap.blockRenames)
        p=source+"/"+snap.blockRenames(k).new;
        if getSimulinkBlockHandle(char(p))>0
            try
                set_param(char(p),'Name',char(snap.blockRenames(k).old));
            catch
            end
        end
    end
end
simunanju.ops.removeOrphanLines(sys,preSys);
simunanju.ops.removeOrphanLines(bdroot(sys),preRoot);
end

function target=findSiblingTarget(source,snap)
parent=snap.parent;
cands=find_system(char(parent),'SearchDepth',1,'Type','Block','BlockType','SubSystem');
if ischar(cands), cands={cands}; end
target="";
for k=1:numel(cands)
    b=string(cands{k});
    if b==string(source), continue; end
    if any(ismember(snap.inNames,portNames(get_param(b,'Handle'),"Inport")))|| ...
            any(ismember(snap.outNames,portNames(get_param(b,'Handle'),"Outport")))
        target=b; return;
    end
end
end

function ext=captureExternal(S,~,~)
ext=struct('in',struct('idx',{},'srcPath',{},'srcIdx',{},'pts',{},'name',{}), ...
    'out',struct('idx',{},'dests',{}));
ph=get_param(S,'PortHandles');
for p=1:numel(ph.Inport)
    l=get_param(ph.Inport(p),'Line');
    e=struct('idx',p,'srcPath',"",'srcIdx',0,'pts',[],'name',"");
    if l>0
        root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
        if isscalar(sp)&&sp>0
            e.srcPath=string(get_param(sp,'Parent'));
            e.srcIdx=find(get_param(e.srcPath,'PortHandles').Outport==sp,1);
            seg=leafInto(root,ph.Inport(p));
            if seg>0
                e.pts=get_param(seg,'Points');
                e.name=string(get_param(seg,'Name'));
            end
        end
    end
    ext.in(end+1)=e;
end
for p=1:numel(ph.Outport)
    l=get_param(ph.Outport(p),'Line');
    e=struct('idx',p,'dests',struct('path',{},'idx',{},'pts',{},'name',{}));
    if l>0
        for sg=segmentsOf(lineRoot(l))'
            dps=get_param(sg,'DstPortHandle');
            for dp=reshape(dps,1,[])
                if dp<=0, continue; end
                db=get_param(dp,'Parent');
                idx=find(get_param(db,'PortHandles').Inport==dp,1);
                if isempty(idx), continue; end
                e.dests(end+1)=struct('path',string(db),'idx',idx, ...
                    'pts',get_param(sg,'Points'), ...
                    'name',string(get_param(sg,'Name')));
            end
        end
    end
    ext.out(end+1)=e;
end
end

function rewireToTarget(target,~,ext,sys)
parent=char(get_param(char(target),'Parent'));
% New target ports carry the source port block names.
for k=1:numel(ext.in)
    e=ext.in(k);
    if strlength(e.srcPath)==0, continue; end
    name=ext.sourceIn(e.idx);
    idx=findPortIndex(target,name,"Inport");
    if idx<=0, continue; end
    lh=add_line(parent,char(relSpec(e.srcPath,e.srcIdx,sys)), ...
        char(relSpec(target,idx,sys)),'autorouting','on');
    if strlength(e.name)>0
        try
            set_param(lh,'Name',char(e.name));
        catch
        end
    end
    try
        set_param(lh,'Points',e.pts);
    catch
    end
end
for k=1:numel(ext.out)
    e=ext.out(k);
    name=ext.sourceOut(e.idx);
    idx=findPortIndex(target,name,"Outport");
    if idx<=0, continue; end
    for q=1:numel(e.dests)
        d=e.dests(q);
        lh=add_line(parent,char(relSpec(target,idx,sys)), ...
            char(relSpec(d.path,d.idx,sys)),'autorouting','on');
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
end
end

function entries=annotationEntries(S)
if isnumeric(S), sys=getfullname(S); else, sys=char(S); end
handles=find_system(sys,'FindAll','on','Type','annotation');
if ischar(handles)
    handles={handles};
elseif ~iscell(handles)
    handles=num2cell(handles);
end
entries=struct('text',{},'pos',{},'handle',{});
for k=1:numel(handles)
    h=handles{k};
    entries(end+1)=struct('text',string(get_param(h,'Text')), ...
        'pos',get_param(h,'Position'),'handle',h);
end
end

function removeCopiedAnnotations(target,snap)
cur=annotationEntries(target);
for k=1:numel(cur)
    text=cur(k).text;
    if ~any([snap.anns.text]==text), continue; end
    sameBefore=false;
    for j=1:numel(snap.targetAnns)
        if snap.targetAnns(j).text==text&&isequal(snap.targetAnns(j).pos,cur(k).pos)
            sameBefore=true; break;
        end
    end
    if ~sameBefore
        try
            delete(cur(k).handle);
        catch
        end
    end
end
end

function removeAddedPortLines(target,snap)
for k=1:numel(snap.inNames)
    p=target+"/"+snap.inNames(k);
    if getSimulinkBlockHandle(char(p))<=0, continue; end
    ph=get_param(char(p),'PortHandles');
    if isempty(ph.Inport), continue; end
    l=get_param(ph.Inport(1),'Line');
    if l<=0, continue; end
    seg=leafInto(lineRoot(l),ph.Inport(1));
    if seg>0, delete_line(seg); end
end
for k=1:numel(snap.outNames)
    p=target+"/"+snap.outNames(k);
    if getSimulinkBlockHandle(char(p))<=0, continue; end
    ph=get_param(char(p),'PortHandles');
    for q=reshape(ph.Outport,1,[])
        l=get_param(q,'Line');
        if l>0, delete_line(lineRoot(l)); end
    end
end
end

function rewireFromSource(source,ext,sys)
parent=char(get_param(char(source),'Parent'));
for k=1:numel(ext.out)
    for q=1:numel(ext.out(k).dests)
        d=ext.out(k).dests(q);
        b=getSimulinkBlockHandle(char(d.path));
        if b<=0, continue; end
        ph=get_param(b,'PortHandles');
        if d.idx<=numel(ph.Inport)
            l=get_param(ph.Inport(d.idx),'Line');
            if l>0, delete_line(l); end
        end
    end
end
for k=1:numel(ext.in)
    e=ext.in(k);
    if strlength(e.srcPath)==0, continue; end
    lh=add_line(parent,char(relSpec(e.srcPath,e.srcIdx,sys)), ...
        char(relSpec(source,e.idx,sys)),'autorouting','on');
    if strlength(e.name)>0
        try
            set_param(lh,'Name',char(e.name));
        catch
        end
    end
    try
        set_param(lh,'Points',e.pts);
    catch
    end
end
for k=1:numel(ext.out)
    e=ext.out(k);
    for q=1:numel(e.dests)
        d=e.dests(q);
        lh=add_line(parent,char(relSpec(source,e.idx,sys)), ...
            char(relSpec(d.path,d.idx,sys)),'autorouting','on');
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
end
end

function removeExternalLines(S,ext,~) %#ok<INUSD>
h=getSimulinkBlockHandle(char(S));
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

function idx=findPortIndex(S,name,type)
if strlength(name)==0, idx=0; return; end
ports=find_system(char(S),'SearchDepth',1,'Type','Block','BlockType',type);
if ischar(ports), ports={ports}; end
idx=0;
for k=1:numel(ports)
    if string(get_param(ports{k},'Name'))==name
        idx=str2double(get_param(ports{k},'Port')); return;
    end
end
end

function names=directBlockNames(S)
blocks=find_system(char(S),'SearchDepth',1,'Type','Block','BlockType','SubSystem');
if ischar(blocks), blocks={blocks}; end
all=find_system(char(S),'SearchDepth',1,'Type','Block');
if ischar(all), all={all}; end
names=strings(0,1);
for k=1:numel(all)
    if strcmp(all{k},char(S)), continue; end
    bt=get_param(all{k},'BlockType');
    if any(strcmp(bt,{'Inport','Outport'})), continue; end
    names(end+1,1)=string(get_param(all{k},'Name'));
end
end

function rebuildPorts(tmp,T,snap)
% copyContentsToSubsystem drops the temporary model's top-level ports. Recreate
% the source interface blocks inside T and reconnect their internal lines.
for k=1:numel(snap.inNames)
    name=snap.inNames(k); src=tmp+"/"+name;
    if getSimulinkBlockHandle(char(src))<=0, continue; end
    dst=T+"/"+name;
    if getSimulinkBlockHandle(char(dst))<=0
        add_block('built-in/Inport',char(dst),'Position',get_param(char(src),'Position'));
    end
    ph=get_param(char(src),'PortHandles'); l=get_param(ph.Outport(1),'Line');
    if l<=0, continue; end
    for sg=segmentsOf(lineRoot(l))'
        dps=get_param(sg,'DstPortHandle');
        for dp=reshape(dps,1,[])
            if dp<=0, continue; end
            db=get_param(dp,'Parent');
            idx=find(get_param(db,'PortHandles').Inport==dp,1);
            if isempty(idx), continue; end
            rel=extractAfter(string(db),strlength(string(tmp))+1);
            try
                add_line(char(T),char(name+"/1"),char(rel+"/"+string(idx)),'autorouting','on');
            catch
            end
        end
    end
end
for k=1:numel(snap.outNames)
    name=snap.outNames(k); src=tmp+"/"+name;
    if getSimulinkBlockHandle(char(src))<=0, continue; end
    dst=T+"/"+name;
    if getSimulinkBlockHandle(char(dst))<=0
        add_block('built-in/Outport',char(dst),'Position',get_param(char(src),'Position'));
    end
    ph=get_param(char(src),'PortHandles'); l=get_param(ph.Inport(1),'Line');
    if l<=0, continue; end
    root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
    if ~isscalar(sp)||sp<=0, continue; end
    sb=string(get_param(sp,'Parent')); rel=extractAfter(sb,strlength(string(tmp))+1);
    idx=find(get_param(sb,'PortHandles').Outport==sp,1);
    if isempty(idx), continue; end
    try
        add_line(char(T),char(rel+"/"+string(idx)),char(name+"/1"),'autorouting','on');
    catch
    end
end
end

function names=portNames(h,type)
ports=find_system(getfullname(h),'SearchDepth',1,'Type','Block','BlockType',type);
if ischar(ports), ports={ports}; end
names=strings(0,1);
for k=1:numel(ports), names(end+1,1)=string(get_param(ports{k},'Name')); end %#ok<AGROW>
end

function snap=snapshotSubsystem(h)
snap=struct(); snap.path=string(getfullname(h)); snap.pos=get_param(h,'Position');
snap.parent=string(get_param(h,'Parent')); snap.props=captureProps(h);
snap.anns=annotationEntries(h);
tmp=matlab.lang.makeValidName("snj_mrg_"+char(java.util.UUID.randomUUID()));
tmp=tmp(1:min(end,40));
new_system(tmp,'Model','ErrorIfShadowed');
Simulink.SubSystem.copyContentsToBlockDiagram(getfullname(h),tmp);
all=find_system(tmp,'SearchDepth',1,'Type','Block');
all=all(~strcmp(all,tmp));
snap.blockNames=strings(0,1); snap.inNames=strings(0,1); snap.outNames=strings(0,1);
for k=1:numel(all)
    bt=get_param(all{k},'BlockType');
    nm=string(get_param(all{k},'Name'));
    if strcmp(bt,'Inport'), snap.inNames(end+1,1)=nm;
    elseif strcmp(bt,'Outport')
        snap.outNames(end+1,1)=nm;
    else
        snap.blockNames(end+1,1)=nm;
    end
end
file=[tempname '.slx'];
save_system(tmp,file);
close_system(tmp,0);
snap.file=file;
end

function tmp=loadSnapshot(snap)
[~,base]=fileparts(snap.file);
tmp=matlab.lang.makeValidName(base);
load_system(snap.file);
end

function closeIfLoaded(m)
if bdIsLoaded(m), close_system(m,0); end
end

function deleteIfExists(p)
if getSimulinkBlockHandle(p)>0, delete_block(p); end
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

function handles=resolveHandles(blocks)
handles=zeros(0,1);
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

function name=uniquePortName(sys,base)
name=base; n=1;
while getSimulinkBlockHandle(char(sys+"/"+name))>0
    name=base+"_"+string(n); n=n+1;
end
end

function name=uniqueBlockNameIn(sys,base)
name=base; n=1;
while getSimulinkBlockHandle(char(sys+"/"+name))>0
    name=base+"_"+string(n); n=n+1;
end
end
