function undoPortBlocks(srcSys,destSys,names,entries,order,created)
for k=numel(created):-1:1
    simunanju.ops.removeCreatedPath(created{k});
end
for k=1:numel(names)
    p=destSys+"/"+names(k);
    if getSimulinkBlockHandle(char(p))>0
        removePortNet(p);
        try
            delete_block(char(p));
        catch
        end
    end
end
for k=1:numel(entries)
    e=entries(k);
    p=srcSys+"/"+e.name;
    add_block(['built-in/' char(e.type)],char(p),'Position',e.pos);
    applyProps(p,e.props);
end
restoreOrder(srcSys,order);
% Top-level port blocks also have internal connections. Only the external
% ancestor legs are absent at the model root.

for k=1:numel(entries)
    e=entries(k);
    if e.type=="Inport"
        for q=1:numel(e.dests)
            d=e.dests(q);
            if any(srcSys+"/"+names(:)==d.path & [entries.type].'=="Outport"),continue;end
            clearDest(d.path,d.idx);
            lh=add_line(char(srcSys),char(e.name+"/1"), ...
                char(relSpec(d.path,d.idx,srcSys)),'autorouting','on');
            setLine(lh,d.pts,d.name);
        end
        if strlength(e.extSrcPath)>0
            pnum=findPort(e.name,srcSys,"Inport");
            lh=add_line(char(get_param(char(srcSys),'Parent')), ...
                char(relSpec(e.extSrcPath,e.extSrcIdx,string(get_param(char(srcSys),'Parent')))), ...
                char(relSpec(srcSys,pnum,string(get_param(char(srcSys),'Parent')))),'autorouting','on');
            setLine(lh,e.pts,e.lineName);
        end
    else
        if strlength(e.srcPath)>0
            clearDest(string(srcSys)+"/"+e.name,1);
            lh=add_line(char(srcSys),char(relSpec(e.srcPath,e.srcIdx,srcSys)), ...
                char(e.name+"/1"),'autorouting','on');
            setLine(lh,e.pts,e.lineName);
        end
        for q=1:numel(e.extDests)
            d=e.extDests(q);
            clearDest(d.path,d.idx);
            pnum=findPort(e.name,srcSys,"Outport");
            parent=string(get_param(char(srcSys),'Parent'));
            lh=add_line(char(parent),char(relSpec(srcSys,pnum,parent)), ...
                char(relSpec(d.path,d.idx,parent)),'autorouting','on');
            setLine(lh,d.pts,d.name);
        end
    end
end
end

function restoreOrder(srcSys,order)
for type={'in','out'}
    if type{1}=="in", entries=order.in; blockType="Inport"; else, entries=order.out; blockType="Outport"; end
    for p=1:numel(entries)
        k=find([entries.port]==p,1);
        if isempty(k), continue; end
        path=srcSys+"/"+entries(k).name;
        if getSimulinkBlockHandle(char(path))<=0, continue; end
        cur=str2double(get_param(char(path),'Port'));
        if cur==p, continue; end
        try
            set_param(char(path),'Port',num2str(p));
        catch
        end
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

function removePortNet(p)
ph=get_param(char(p),'PortHandles');
for q=reshape(ph.Inport,1,[])
    l=get_param(q,'Line');
    if l>0
        seg=leafInto(lineRoot(l),q);
        if seg>0, delete_line(seg); end
    end
end
for q=reshape(ph.Outport,1,[])
    l=get_param(q,'Line');
    if l>0, delete_line(lineRoot(l)); end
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

function setLine(lh,pts,nm)
if lh<=0, return; end
try
    set_param(lh,'Points',pts);
catch
end
if strlength(nm)>0
    try
        set_param(lh,'Name',char(nm));
    catch
    end
end
end
