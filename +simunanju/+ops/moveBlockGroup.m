function [report,boundary]=moveBlockGroup(blocks,destSys)
%MOVEBLOCKGROUP Move a group of blocks to another system and preserve boundary signals.
% Internal lines/parameters are preserved through a temporary model. Boundary
% connections are captured before the move: ports on the source system boundary
% are resolved to their external parent signals, then reconnected through the
% hierarchy after the move. Port blocks themselves cannot be moved by this path.
arguments
    blocks
    destSys
end
handles=resolveHandles(blocks);
if isempty(handles)
    error('simunanju:move:NoSelection','Select at least one block.');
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
names=strings(numel(handles),1);
for k=1:numel(handles)
    if any(strcmp(get_param(handles(k),'BlockType'),{'Inport','Outport'}))
        error('simunanju:move:PortBlock', ...
            'Moving an Inport/Outport block itself is not supported; select its neighbours instead.');
    end
    names(k)=string(get_param(handles(k),'Name'));
    if getSimulinkBlockHandle(destSys+"/"+names(k))>0
        error('simunanju:move:NameConflict', ...
            'Destination already contains a block named %s.',names(k));
    end
end
boundary=captureBoundary(handles,srcSys,names);
boundary.before=captureWiring(srcSys);
if ~isModel(srcSys) && strcmp(get_param(srcSys,'Parent'),destSys)
    boundary.parentBefore=captureWiring(destSys);
end
removePortExternalLines(boundary,srcSys);
% Programmatic deletion leaves branch segments of a shared net dangling; the
% editor heals them, delete_block does not. Capture what was already orphaned
% before this edit, so only the edit's own leftovers are removed.
preSrc=simunanju.ops.orphanLines(srcSys);
preDst=simunanju.ops.orphanLines(destSys);
pos=zeros(numel(handles),4);
for k=1:numel(handles), pos(k,:)=get_param(handles(k),'Position'); end
moveCore(handles,srcSys,destSys,names,pos);
simunanju.ops.removeOrphanLines(srcSys,preSrc);
simunanju.ops.removeOrphanLines(destSys,preDst);
report=struct('moved',destSys+"/"+names,'from',srcSys,'to',destSys);
end

function boundary=captureBoundary(handles,srcSys,names)
boundary=struct('srcSys',srcSys, ...
    'in',struct('name',{},'idx',{},'origPath',{},'origIdx',{}, ...
    'extPath',{},'extIdx',{},'pts',{},'lineName',{}), ...
    'out',struct('name',{},'idx',{},'origPath',{},'origIdx',{}, ...
    'extPath',{},'extIdx',{},'pts',{},'lineName',{}), ...
    'portIn',struct('srcPath',{},'srcIdx',{},'portIdx',{},'pts',{},'lineName',{}), ...
    'portOut',struct('path',{},'idx',{},'portIdx',{},'pts',{},'lineName',{}));
selected=srcSys+"/"+names;
for k=1:numel(handles)
    ph=get_param(handles(k),'PortHandles');
    for p=1:numel(ph.Inport)
        l=get_param(ph.Inport(p),'Line');
        if l<=0, continue; end
        root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
        if ~isscalar(sp)||sp<=0, continue; end
        srcPath=string(get_param(sp,'Parent'));
        if any(selected==srcPath), continue; end
        srcIdx=find(get_param(srcPath,'PortHandles').Outport==sp,1);
        if isempty(srcIdx), continue; end
        seg=leafInto(root,ph.Inport(p));
        if seg<=0, continue; end
        pts=get_param(seg,'Points'); nm=string(get_param(seg,'Name'));
        [origPath,origIdx,extPath,extIdx,extPts,extNm]=resolveInputSource( ...
            srcPath,srcIdx,srcSys,pts,nm);
        boundary.in(end+1)=struct('name',names(k),'idx',p, ...
            'origPath',origPath,'origIdx',origIdx, ...
            'extPath',extPath,'extIdx',extIdx, ...
            'pts',extPts,'lineName',extNm);
    end
    for p=1:numel(ph.Outport)
        l=get_param(ph.Outport(p),'Line');
        if l<=0, continue; end
        for sg=segmentsOf(lineRoot(l))'
            if any(get_param(sg,'LineChildren')>0),continue;end
            dps=get_param(sg,'DstPortHandle');
            for dp=reshape(dps,1,[])
                if dp<=0, continue; end
                dstPath=string(get_param(dp,'Parent'));
                if any(selected==dstPath), continue; end
                dstIdx=find(get_param(dstPath,'PortHandles').Inport==dp,1);
                if isempty(dstIdx), continue; end
                pts=get_param(sg,'Points'); nm=string(get_param(sg,'Name'));
                ext=resolveOutputDest(dstPath,dstIdx,srcSys,pts,nm);
                for q=1:numel(ext)
                    boundary.out(end+1)=struct('name',names(k),'idx',p, ...
                        'origPath',ext(q).origPath,'origIdx',ext(q).origIdx, ...
                        'extPath',ext(q).extPath,'extIdx',ext(q).extIdx, ...
                        'pts',ext(q).pts,'lineName',ext(q).name);
                end
            end
        end
    end
end
if ~isModel(srcSys)
    sph=get_param(char(srcSys),'PortHandles');
    for k=1:numel(handles)
        bt=get_param(handles(k),'BlockType');
        if strcmp(bt,'Inport')
            pnum=str2double(get_param(handles(k),'Port'));
            if pnum>=1&&pnum<=numel(sph.Inport)
                l=get_param(sph.Inport(pnum),'Line');
                if l>0
                    root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
                    if isscalar(sp)&&sp>0
                        srcPath=string(get_param(sp,'Parent'));
                        srcIdx=find(get_param(srcPath,'PortHandles').Outport==sp,1);
                        if ~isempty(srcIdx)
                            seg=leafInto(root,sph.Inport(pnum));
                            boundary.portIn(end+1)=struct('srcPath',srcPath, ...
                                'srcIdx',srcIdx,'portIdx',pnum, ...
                                'pts',get_param(seg,'Points'), ...
                                'lineName',string(get_param(seg,'Name')));
                        end
                    end
                end
            end
        elseif strcmp(bt,'Outport')
            pnum=str2double(get_param(handles(k),'Port'));
            if pnum>=1&&pnum<=numel(sph.Outport)
                l=get_param(sph.Outport(pnum),'Line');
                if l>0
                    for sg=segmentsOf(lineRoot(l))'
                        dps=get_param(sg,'DstPortHandle');
                        for dp=reshape(dps,1,[])
                            if dp<=0, continue; end
                            db=get_param(dp,'Parent');
                            idx=find(get_param(db,'PortHandles').Inport==dp,1);
                            if isempty(idx), continue; end
                            boundary.portOut(end+1)=struct('path',string(db), ...
                                'idx',idx,'portIdx',pnum,'pts',get_param(sg,'Points'), ...
                                'lineName',string(get_param(sg,'Name')));
                        end
                    end
                end
            end
        end
    end
end
end

function [origPath,origIdx,extPath,extIdx,pts,nm]=resolveInputSource(srcPath,srcIdx,srcSys,pts,nm)
origPath=srcPath; origIdx=srcIdx; extPath=srcPath; extIdx=srcIdx;
if ~isInport(srcPath)||string(get_param(srcPath,'Parent'))~=srcSys, return; end
if isModel(srcSys), return; end
portNum=str2double(get_param(srcPath,'Port'));
ph=get_param(char(srcSys),'PortHandles');
if isempty(ph.Inport)||portNum>numel(ph.Inport), return; end
l=get_param(ph.Inport(portNum),'Line');
if l<=0, extPath=""; extIdx=0; return; end
root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
if ~isscalar(sp)||sp<=0, extPath=""; extIdx=0; return; end
extPath=string(get_param(sp,'Parent')); extIdx=find(get_param(extPath,'PortHandles').Outport==sp,1);
seg=leafInto(root,ph.Inport(portNum));
if seg>0
    pts=get_param(seg,'Points'); nm=string(get_param(seg,'Name'));
end
end

function ext=resolveOutputDest(dstPath,dstIdx,srcSys,pts,nm)
if ~isOutport(dstPath)||string(get_param(dstPath,'Parent'))~=srcSys||isModel(srcSys)
    ext=struct('origPath',dstPath,'origIdx',dstIdx,'extPath',dstPath, ...
        'extIdx',dstIdx,'pts',{pts},'name',nm);
    return
end
portNum=str2double(get_param(dstPath,'Port'));
ph=get_param(char(srcSys),'PortHandles');
ext=struct('origPath',{},'origIdx',{},'extPath',{},'extIdx',{},'pts',{},'name',{});
if isempty(ph.Outport)||portNum>numel(ph.Outport)
    ext=struct('origPath',dstPath,'origIdx',dstIdx,'extPath',dstPath, ...
        'extIdx',dstIdx,'pts',{pts},'name',nm);
    return
end
l=get_param(ph.Outport(portNum),'Line');
if l<=0
    ext=struct('origPath',dstPath,'origIdx',dstIdx,'extPath',"", ...
        'extIdx',0,'pts',{pts},'name',nm);
    return
end
for sg=segmentsOf(lineRoot(l))'
    if any(get_param(sg,'LineChildren')>0),continue;end
    dps=get_param(sg,'DstPortHandle');
    for dp=reshape(dps,1,[])
        if dp<=0, continue; end
        db=get_param(dp,'Parent');
        idx=find(get_param(db,'PortHandles').Inport==dp,1);
        if isempty(idx), continue; end
        ext(end+1)=struct('origPath',dstPath,'origIdx',dstIdx, ...
            'extPath',string(db),'extIdx',idx, ...
            'pts',get_param(sg,'Points'),'name',string(get_param(sg,'Name')));
    end
end
if isempty(ext)
    ext=struct('origPath',dstPath,'origIdx',dstIdx,'extPath',"", ...
        'extIdx',0,'pts',{pts},'name',nm);
end
end

function removePortExternalLines(boundary,srcSys)
if isModel(srcSys), return; end
sph=get_param(char(srcSys),'PortHandles');
for k=1:numel(boundary.portIn)
    pnum=boundary.portIn(k).portIdx;
    if pnum<1||pnum>numel(sph.Inport), continue; end
    l=get_param(sph.Inport(pnum),'Line');
    if l<=0, continue; end
    seg=leafInto(lineRoot(l),sph.Inport(pnum));
    if seg>0, delete_line(seg); end
end
for k=1:numel(boundary.portOut)
    pnum=boundary.portOut(k).portIdx;
    if pnum<1||pnum>numel(sph.Outport), continue; end
    l=get_param(sph.Outport(pnum),'Line');
    if l>0, delete_line(lineRoot(l)); end
end
end

function moveCore(handles,srcSys,destSys,names,pos)
tmp=mkTempModel(); tmp2="";
try
    if isModel(srcSys)
        tmpSub=tmp+"/C";
        add_block('built-in/SubSystem',char(tmpSub),'Position',[50 50 150 150]);
        Simulink.BlockDiagram.copyContentsToSubsystem(char(srcSys),char(tmpSub));
        container=tmpSub;
    else
        Simulink.SubSystem.copyContentsToBlockDiagram(char(srcSys),char(tmp));
        container=tmp;
    end
    deleteUnselected(container,names);
    pos2=blockExtent(pos);
    dName=uniqueName(destSys,"MovedGroup");
    d=destSys+"/"+dName;
    add_block('built-in/SubSystem',char(d),'Position',pos2);
    if isModel(container)
        Simulink.BlockDiagram.copyContentsToSubsystem(char(container),char(d));
    else
        tmp2=mkTempModel();
        Simulink.SubSystem.copyContentsToBlockDiagram(char(container),char(tmp2));
        Simulink.BlockDiagram.copyContentsToSubsystem(char(tmp2),char(d));
    end
    Simulink.BlockDiagram.expandSubsystem(char(d),'CreateArea','off');
    for k=1:numel(handles)
        if ishandle(handles(k)), delete_block(handles(k)); end
    end
    for k=1:numel(names)
        p=destSys+"/"+names(k);
        if getSimulinkBlockHandle(char(p))>0
            set_param(char(p),'Position',pos(k,:));
        end
    end
catch ME
    closeTemp(tmp,tmp2);
    rethrow(ME);
end
closeTemp(tmp,tmp2);
end

function deleteUnselected(container,names)
blocks=find_system(container,'SearchDepth',1,'Type','Block');
if ischar(blocks), blocks={blocks}; end
for k=1:numel(blocks)
    b=blocks{k};
    if strcmp(b,container), continue; end
    rel=relativeName(string(b),string(container));
    if ~any(names==rel)
        delete_block(b);
    end
end
end

function rel=relativeName(path,sys)
rel=extractAfter(string(path),strlength(string(sys))+1);
end

function tf=isModel(sys)
tf=strcmp(get_param(char(sys),'Type'),'block_diagram');
end

function tf=isInport(path)
tf=strcmp(get_param(char(path),'BlockType'),'Inport');
end

function tf=isOutport(path)
tf=strcmp(get_param(char(path),'BlockType'),'Outport');
end

function name=mkTempModel()
name=matlab.lang.makeValidName("snj_move_"+char(java.util.UUID.randomUUID()));
name=name(1:min(end,40));
new_system(name,'Model','ErrorIfShadowed');
end

function closeTemp(a,b)
if bdIsLoaded(char(a)), close_system(char(a),0); end
if strlength(b)>0&&bdIsLoaded(char(b)), close_system(char(b),0); end
end

function pos=blockExtent(pos)
pos=[min(pos(:,1))-40 min(pos(:,2))-40 max(pos(:,3))+40 max(pos(:,4))+40];
end

function name=uniqueName(sys,base)
name=base; n=1;
while getSimulinkBlockHandle(sys+"/"+name)>0
    name=base+"_"+string(n); n=n+1;
end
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
