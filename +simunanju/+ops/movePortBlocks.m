function report=movePortBlocks(blocks,destSys)
%MOVEPORTBLOCKS Move selected Inport/Outport blocks to another system.
% This is the port-block counterpart of moveBlockGroup. Internal connections
% are recreated through the hierarchy; parent external lines are detached
% (moving the port changes the interface) and restored on undo. Original port
% order in the source system is restored.
arguments
    blocks
    destSys
end
handles=resolveHandles(blocks);
if isempty(handles)
    error('simunanju:move:NoSelection','Select at least one port block.');
end
for k=1:numel(handles)
    if ~any(strcmp(get_param(handles(k),'BlockType'),{'Inport','Outport'}))
        error('simunanju:move:MixedPorts', ...
            'Inport/Outport blocks must be moved separately from ordinary blocks.');
    end
end
srcSys=string(get_param(handles(1),'Parent'));
for k=2:numel(handles)
    if string(get_param(handles(k),'Parent'))~=srcSys
        error('simunanju:move:DifferentSystems','All moved blocks must share one system.');
    end
end
destSys=string(destSys);
if destSys==srcSys
    error('simunanju:move:SameSystem','Source and destination systems are identical.');
end
names=arrayfun(@(h) string(get_param(h,'Name')),handles);
for k=1:numel(names)
    if getSimulinkBlockHandle(destSys+"/"+names(k))>0
        error('simunanju:move:NameConflict','Destination already contains %s.',names(k));
    end
end
order=portOrder(srcSys);
entries=captureEntries(handles,names,srcSys);
% Detach at the pin before deleting a port block. delete_block alone can
% leave a dangling limb which then joins the new cross-hierarchy route.
removeExternal(entries,srcSys);
for k=1:numel(handles)
    pins=get_param(handles(k),'PortHandles');
    for p=[pins.Inport(:);pins.Outport(:)].'
        l=get_param(p,'Line'); if l>0,delete_line(l);end
    end
end
for k=1:numel(handles)
    if ishandle(handles(k)), delete_block(handles(k)); end
end
created=cell(0,1);
for k=1:numel(entries)
    e=entries(k);
    p=destSys+"/"+e.name;
    add_block(['built-in/' char(e.type)],char(p),'Position',e.pos);
    applyProps(p,e.props);
end
try
    created=reconnect(entries,srcSys,destSys,created);
catch ME
    simunanju.ops.undoPortBlocks(srcSys,destSys,names,entries,order,created);
    rethrow(ME);
end
report=struct('moved',destSys+"/"+names,'from',srcSys,'to',destSys, ...
    'entries',entries,'order',order,'created',{created},'names',names);
end

function order=portOrder(sys)
order=struct('in',struct('name',{},'port',{}),'out',struct('name',{},'port',{}));
for type={'Inport','Outport'}
    bs=find_system(char(sys),'SearchDepth',1,'Type','Block','BlockType',type{1});
    if ischar(bs), bs={bs}; end
    entries=struct('name',{},'port',{});
    for k=1:numel(bs)
        entries(end+1)=struct('name',string(get_param(bs{k},'Name')), ...
            'port',str2double(get_param(bs{k},'Port')));
    end
    if strcmp(type{1},'Inport'), order.in=entries; else, order.out=entries; end
end
end

function entries=captureEntries(handles,names,srcSys)
entries=struct('name',{},'type',{},'pos',{},'props',{},'dests',{}, ...
    'srcPath',{},'srcIdx',{},'pts',{},'lineName',{}, ...
    'extSrcPath',{},'extSrcIdx',{},'extDests',{});
for k=1:numel(handles)
    h=handles(k); type=string(get_param(h,'BlockType'));
    e=struct('name',names(k),'type',type,'pos',get_param(h,'Position'), ...
        'props',captureProps(h),'dests',{struct('path',{},'idx',{},'pts',{},'name',{})}, ...
        'srcPath',"",'srcIdx',0,'pts',[],'lineName',"", ...
        'extSrcPath',"",'extSrcIdx',0, ...
        'extDests',{struct('path',{},'idx',{},'pts',{},'name',{})});
    ph=get_param(h,'PortHandles');
    if type=="Inport"
        l=get_param(ph.Outport(1),'Line');
        if l>0
            for sg=segmentsOf(lineRoot(l))'
                if any(get_param(sg,'LineChildren')>0),continue;end
                dps=get_param(sg,'DstPortHandle');
                for dp=reshape(dps,1,[])
                    if dp<=0, continue; end
                    db=get_param(dp,'Parent');
                    idx=find(get_param(db,'PortHandles').Inport==dp,1);
                    if isempty(idx), continue; end
                    if ~isempty(e.dests)&&any([e.dests.path]==string(db)&[e.dests.idx]==idx), continue; end
                    e.dests(end+1)=struct('path',string(db),'idx',idx, ...
                        'pts',get_param(sg,'Points'),'name',string(get_param(sg,'Name')));
                end
            end
        end
        % A source can drive several inner blocks. Simulink can enumerate
        % the branches in a different order after undo. Keep the mapping of
        % generated port names to real destination pins stable across redo.
        if numel(e.dests)>1
            keys=[e.dests.path]+"/"+string([e.dests.idx]);
            [~,order]=sort(keys); e.dests=e.dests(order);
        end
        if ~isModel(srcSys)
            pnum=str2double(get_param(h,'Port'));
            sph=get_param(char(srcSys),'PortHandles');
            if pnum>=1&&pnum<=numel(sph.Inport)
                l=get_param(sph.Inport(pnum),'Line');
                if l>0
                    root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
                    if isscalar(sp)&&sp>0
                        e.extSrcPath=string(get_param(sp,'Parent'));
                        e.extSrcIdx=find(get_param(e.extSrcPath,'PortHandles').Outport==sp,1);
                        seg=leafInto(root,sph.Inport(pnum));
                        if seg>0
                            e.pts=get_param(seg,'Points');
                            e.lineName=string(get_param(seg,'Name'));
                        end
                    end
                end
            end
        end
    else
        l=get_param(ph.Inport(1),'Line');
        if l>0
            root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
            if isscalar(sp)&&sp>0
                e.srcPath=string(get_param(sp,'Parent'));
                e.srcIdx=find(get_param(e.srcPath,'PortHandles').Outport==sp,1);
                seg=leafInto(root,ph.Inport(1));
                if seg>0
                    e.pts=get_param(seg,'Points');
                    e.lineName=string(get_param(seg,'Name'));
                end
            end
        end
        if ~isModel(srcSys)
            pnum=str2double(get_param(h,'Port'));
            sph=get_param(char(srcSys),'PortHandles');
            if pnum>=1&&pnum<=numel(sph.Outport)
                l=get_param(sph.Outport(pnum),'Line');
                if l>0
                    for sg=segmentsOf(lineRoot(l))'
                        if any(get_param(sg,'LineChildren')>0),continue;end
                        dps=get_param(sg,'DstPortHandle');
                        for dp=reshape(dps,1,[])
                            if dp<=0, continue; end
                            db=get_param(dp,'Parent');
                            idx=find(get_param(db,'PortHandles').Inport==dp,1);
                            if isempty(idx), continue; end
                            e.extDests(end+1)=struct('path',string(db),'idx',idx, ...
                                'pts',get_param(sg,'Points'),'name',string(get_param(sg,'Name')));
                        end
                    end
                end
            end
        end
    end
    entries(end+1)=e; %#ok<AGROW>
end
end

function removeExternal(entries,srcSys)
if isModel(srcSys), return; end
sph=get_param(char(srcSys),'PortHandles');
for k=1:numel(entries)
    e=entries(k);
    if e.type=="Inport"
        pnum=findPort(e.name,srcSys,"Inport");
        if pnum>0&&pnum<=numel(sph.Inport)
            l=get_param(sph.Inport(pnum),'Line');
            if l>0
                seg=leafInto(lineRoot(l),sph.Inport(pnum));
                if seg>0, delete_line(seg); end
            end
        end
    else
        pnum=findPort(e.name,srcSys,"Outport");
        if pnum>0&&pnum<=numel(sph.Outport)
            l=get_param(sph.Outport(pnum),'Line');
            if l>0, delete_line(lineRoot(l)); end
        end
    end
end
end

function created=reconnect(entries,srcSys,destSys,created)
for k=1:numel(entries)
    e=entries(k);
    if e.type=="Inport"
        for q=1:numel(e.dests)
            d=e.dests(q);
            [tp,ti]=mapSelected(d.path,d.idx,entries,srcSys,destSys);
            clearDest(tp,ti);
            r=simunanju.ops.connectAcrossHierarchy(destSys+"/"+e.name,1, ...
                tp,ti,struct('PortName',e.name));
            created{end+1,1}=r; %#ok<AGROW>
        end
    else
        if strlength(e.srcPath)>0
            [sp,si]=mapSelected(e.srcPath,e.srcIdx,entries,srcSys,destSys);
            clearDest(destSys+"/"+e.name,1);
            r=simunanju.ops.connectAcrossHierarchy(sp,si, ...
                destSys+"/"+e.name,1,struct('PortName',e.name));
            created{end+1,1}=r; %#ok<AGROW>
        end
    end
end
end

function [p,i]=mapSelected(path,idx,entries,srcSys,destSys)
p=path; i=idx;
for k=1:numel(entries)
    if path==srcSys+"/"+entries(k).name
        p=destSys+"/"+entries(k).name;
        if entries(k).type=="Inport", i=1; end
        return
    end
end
end

function pnum=findPort(name,sys,type)
pnum=0;
bs=find_system(char(sys),'SearchDepth',1,'Type','Block','BlockType',type);
if ischar(bs), bs={bs}; end
for k=1:numel(bs)
    if string(get_param(bs{k},'Name'))==string(name)
        pnum=str2double(get_param(bs{k},'Port')); return;
    end
end
end

function clearDest(path,idx)
b=getSimulinkBlockHandle(char(path));
if b<=0, return; end
ph=get_param(b,'PortHandles');
if idx<=numel(ph.Inport)
    l=get_param(ph.Inport(idx),'Line');
    if l>0, delete_line(l); end
end
end

function props=captureProps(h)
props=struct(); names={'Orientation','ForegroundColor','BackgroundColor', ...
    'ShowName','NamePlacement','DropShadow','AttributesFormatString','Description'};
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

function tf=isModel(sys)
tf=strcmp(get_param(char(sys),'Type'),'block_diagram');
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

