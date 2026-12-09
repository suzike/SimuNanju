function report=moveInterface(ctx,sysBlock,opts)
%MOVEINTERFACE Reorder the Inport or Outport blocks of a subsystem interface.
% External signal lines follow the ports, so every internal port block keeps
% its original signal/destination binding. The new port order and the external
% rewiring are one undoable command.
% opts.Direction  "in" or "out"
% opts.Order      desired order: block names, or 1-based indices into the old order
arguments
    ctx
    sysBlock
    opts (1,1) struct = struct()
end
defaults=struct('Direction',"in",'Order',[]);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
direction=string(opts.Direction);
assert(any(direction==["in","out"]),'simunanju:interface:Direction','Direction must be "in" or "out".');
h=resolveOne(sysBlock);
if ~strcmp(get_param(h,'BlockType'),'SubSystem')
    error('simunanju:interface:NotSubsystem','Select a subsystem block.');
end
S=char(getfullname(h)); sys=char(get_param(h,'Parent'));
type="Inport"; if direction=="out", type="Outport"; end
blocks=orderedPortBlocks(S,char(type));
if numel(blocks)<2
    error('simunanju:interface:TooFew','The subsystem has fewer than two %s ports.',type);
end
newOrder=resolveOrder(blocks,opts.Order);
if isempty(newOrder)
    error('simunanju:interface:Order','The requested order is not a permutation of the ports.');
end
% Capture the external wiring and original line geometry keyed by port block.
state=captureExternal(S,direction,blocks);
origOrder=1:numel(blocks);
target=zeros(numel(blocks),1);
for k=1:numel(blocks), target(k)=find(newOrder==k,1); end
report=struct('subsystem',string(S),'direction',direction, ...
    'oldOrder',strings(0,1),'newOrder',strings(0,1),'dryRun',ctx.DryRun);
for k=1:numel(blocks), report.oldOrder(end+1,1)=string(get_param(blocks(k),'Name')); end
report.newOrder=report.oldOrder(newOrder);
if ctx.DryRun, return; end
try
    applyOrder(blocks,target);
    rewire(S,direction,state,sys);
catch ME
    applyOrder(blocks,origOrder);
    rewire(S,direction,state,sys);
    rethrow(ME);
end
try
    ctx.push("移动接口端口", ...
        @() restoreInterface(blocks,origOrder,S,direction,state,sys), ...
        @() restoreInterface(blocks,target,S,direction,state,sys));
catch ME
    restoreInterface(blocks,origOrder,S,direction,state,sys); rethrow(ME);
end
end

function restoreInterface(blocks,target,S,direction,state,sys)
applyOrder(blocks,target);
rewire(S,direction,state,sys);
end

function order=resolveOrder(blocks,requested)
n=numel(blocks);
order=zeros(1,0);
if isempty(requested)
    answer=inputdlg({sprintf('按目标顺序输入端口序号（1..%d，逗号分隔）：',n)}, ...
        '移动接口端口',[1 60],{strjoin(string(1:n),',')});
    if isempty(answer), return; end
    requested=str2num(answer{1});
end
if isstring(requested)||iscellstr(requested)
    names=string(requested);
    order=zeros(1,numel(names));
    for k=1:numel(names)
        idx=find(arrayfun(@(b) string(get_param(b,'Name'))==names(k),blocks),1);
        if isempty(idx), order=zeros(1,0); return; end
        order(k)=idx;
    end
else
    order=double(requested(:)).';
end
if numel(order)~=n||~isequal(sort(order),1:n), order=zeros(1,0); end
end

function blocks=orderedPortBlocks(S,type)
paths=find_system(S,'SearchDepth',1,'Type','Block','BlockType',type);
if ischar(paths), paths={paths}; end
blocks=zeros(numel(paths),1);
for k=1:numel(paths), blocks(k)=get_param(paths{k},'Handle'); end
if isempty(blocks), return; end
ports=arrayfun(@(b) str2double(get_param(b,'Port')),blocks);
[~,idx]=sort(ports); blocks=blocks(idx);
end

function applyOrder(blocks,target)
% Setting Port inserts at a position and shifts the rest; fill 1..N in order.
cur=arrayfun(@(b) str2double(get_param(b,'Port')),blocks);
for p=1:numel(blocks)
    k=find(target==p,1);
    if isempty(k)||cur(k)==p, continue; end
    try
        set_param(blocks(k),'Port',num2str(p));
    catch
    end
    cur=arrayfun(@(b) str2double(get_param(b,'Port')),blocks);
end
end

function state=captureExternal(S,direction,blocks)
state=struct('block',{},'srcPath',{},'srcIdx',{},'lineName',{}, ...
    'dests',{},'pts',{});
subPh=get_param(S,'PortHandles');
for k=1:numel(blocks)
    entry=struct('block',blocks(k),'srcPath',"",'srcIdx',0, ...
        'lineName',"",'dests',{struct('path',{},'idx',{},'pts',{},'name',{})},'pts',{{}});
    p=str2double(get_param(blocks(k),'Port'));
    if direction=="in"
        if p<=numel(subPh.Inport)
            l=get_param(subPh.Inport(p),'Line');
            if l>0
                root=lineRoot(l);
                sp=get_param(root,'SrcPortHandle');
                if isscalar(sp)&&sp>0
                    sbpath=string(get_param(sp,'Parent'));
                    sidx=find(get_param(sbpath,'PortHandles').Outport==sp,1);
                    if ~isempty(sidx)
                        entry.srcPath=sbpath; entry.srcIdx=sidx;
                    end
                end
                seg=leafInto(root,subPh.Inport(p));
                if seg>0
                    entry.lineName=string(get_param(seg,'Name'));
                    entry.pts=get_param(seg,'Points');
                end
            end
        end
    else
        if p<=numel(subPh.Outport)
            l=get_param(subPh.Outport(p),'Line');
            if l>0
                for sg=segmentsOf(lineRoot(l))'
                    dps=get_param(sg,'DstPortHandle');
                    for dp=reshape(dps,1,[])
                        if dp<=0, continue; end
                        db=get_param(dp,'Parent');
                        idx=find(get_param(db,'PortHandles').Inport==dp,1);
                        if isempty(idx), continue; end
                        if ~isempty(entry.dests) && ...
                                any([entry.dests.path]==string(db)&[entry.dests.idx]==idx)
                            continue;
                        end
                        d=struct('path',string(db),'idx',idx, ...
                            'pts',get_param(sg,'Points'), ...
                            'name',string(get_param(sg,'Name')));
                        entry.dests(end+1)=d;
                    end
                end
            end
        end
    end
    state(end+1)=entry; %#ok<AGROW>
end
end

function rewire(S,direction,state,sys)
% Remove existing external lines of this interface, then reconnect each
% original source/destination to the port block's new index.
if direction=="in"
    ph=get_param(S,'PortHandles');
    for p=reshape(ph.Inport,1,[])
        l=get_param(p,'Line');
        if l<=0, continue; end
        seg=leafInto(lineRoot(l),p);
        if seg>0, delete_line(seg); end
    end
else
    ph=get_param(S,'PortHandles');
    for p=reshape(ph.Outport,1,[])
        l=get_param(p,'Line');
        if l>0, delete_line(lineRoot(l)); end
    end
end
for k=1:numel(state)
    q=str2double(get_param(state(k).block,'Port'));
    if direction=="in"
        if strlength(state(k).srcPath)==0, continue; end
        lh=add_line(sys,char(relSpec(state(k).srcPath,state(k).srcIdx,sys)), ...
            char(relSpec(string(S),q,sys)),'autorouting','on');
        if strlength(state(k).lineName)>0
            try
                set_param(lh,'Name',char(state(k).lineName));
            catch
            end
        end
        if ~isempty(state(k).pts)
            try
                set_param(lh,'Points',state(k).pts);
            catch
            end
        end
    else
        for j=1:numel(state(k).dests)
            d=state(k).dests(j);
            lh=add_line(sys,char(relSpec(string(S),q,sys)), ...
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
end

function seg=leafInto(root,port)
seg=0;
for s=segmentsOf(root)'
    ch=get_param(s,'LineChildren');
    if any(ch>0), continue; end
    if any(get_param(s,'DstPortHandle')==port), seg=s; return; end
end
end

function r=relSpec(blockPath,idx,sys)
b=string(blockPath); prefix=string(sys)+"/";
if startsWith(b,prefix), b=extractAfter(b,strlength(prefix)); end
r=b+"/"+string(idx);
end

function h=resolveOne(block)
if isnumeric(block), h=double(block); return; end
h=getSimulinkBlockHandle(char(block));
if h<=0, h=get_param(char(block),'Handle'); end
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
