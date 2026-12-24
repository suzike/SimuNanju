function report = applyLayoutInPlace(r,ctx)
%APPLYLAYOUTINPLACE Replay the accepted geometry on the existing diagram.
%   Only direct-child graphical properties and existing line Points are
%   written. No save, line reconstruction, router fallback or link edit.
%   A different tree/unsupported visual change fails before a write. A
%   setter/readback failure restores the original frame before it propagates.
arguments
    r (1,1) struct
    ctx = []
end
report=struct('movedBlocks',0,'copiedNets',0,'skippedNets',0,'routedFallback',0, ...
    'lineTreeRegrouped',false,'undo',false,'reason','');
assert(isfield(r,'accepted') && r.accepted,'simunanju:apply:NotAccepted','没有通过门禁的布局，不写回。');
if ~isempty(ctx) && ctx.DryRun, report.reason='试运行：未写入模型或历史'; return; end
assert(isfield(r,'file') && isfile(r.file),'simunanju:apply:NoFile','已验收的布局文件不存在。');
dirtyCopy=isfield(r,'kind') && strcmp(r.kind,'diagram-only');
if dirtyCopy, live=char(r.sourceScope); else, live=char(r.scope); end
root=bdroot(live); assertWritable(live);
if ~isempty(ctx), assert(strcmp(ctx.SystemPath,live),'simunanju:apply:ScopeMismatch','撤销上下文不是当前图层。'); end
if ~dirtyCopy
    assert(strcmp(get_param(root,'Dirty'),'off'),'simunanju:apply:Unsaved','已保存模型的预览不能覆盖未保存的修改。');
    if isfield(r,'source'), assert(sameFile(r.source,get_param(root,'FileName')),'simunanju:apply:SourceChanged','当前模型不是预览的源文件。'); end
    if isfield(r,'sourceChecksum')
        assert(strcmp(r.sourceChecksum,Simulink.getFileChecksum(get_param(root,'FileName'))),'simunanju:apply:SourceChanged','源文件已变化；请重新布局。');
    end
end
if isfield(r,'previewChecksum')
    assert(strcmp(r.previewChecksum,Simulink.getFileChecksum(r.file)), ...
        'simunanju:apply:PreviewChanged','预览文件已更改；未加载或写入该副本。');
end
copy=char(r.previewScope); [~,name]=fileparts(r.file);
assert(strcmp(copy,name)||startsWith(copy,[name '/']),'simunanju:apply:ScopeMismatch','预览作用域不在目标文件中。');
assert(~strcmp(name,root),'simunanju:apply:ScopeMismatch','不能把源模型作为预览加载。');
if ~dirtyCopy
    assert(strcmp(live(numel(root)+1:end),copy(numel(name)+1:end)),'simunanju:apply:ScopeMismatch','图层路径不一致。');
end
if bdIsLoaded(name)
    assert(sameFile(r.file,get_param(name,'FileName'))&&strcmp(get_param(name,'Dirty'),'off'), ...
        'simunanju:apply:PreviewChanged','同名模型不是对应的干净预览；未写入、未关闭模型。');
else
    h=load_system(r.file); owned=onCleanup(@()close_system(h,0)); %#ok<NASGU>
end
[s0,g0]=simunanju.layout.diagramSignature(live);
if isfield(r,'previewGeometry')
    [s1,g1]=simunanju.layout.diagramSignature(copy);
    assert(isequaln(g1,r.previewGeometry) && isequal(noteSnapshot(copy),r.previewNotes) && ...
        isequaln(simunanju.layout.styleSnapshot(copy),r.previewStyle), ...
        'simunanju:apply:PreviewChanged','预览画布与已验收的几何、标注或样式不一致。');
else
    s1=simunanju.layout.diagramSignature(copy);
end
assert(isequaln(s0,s1),'simunanju:apply:SourceChanged','预览与当前图的块、端口或信号不一致。');
if dirtyCopy
    assert(isfield(r,'liveSignature')&&isequaln(s0,r.liveSignature), ...
        'simunanju:apply:SourceChanged','内存图已改动，请重新布局。');
end
% Even a clean editor can re-route on first open, and moving a note does not
% change diagramSignature. Never overwrite either edit with a stale preview.
if isfield(r,'liveGeometry')
    assert(isequaln(g0,r.liveGeometry) && isequaln(simunanju.layout.styleSnapshot(live),r.liveStyle), ...
        'simunanju:apply:SourceChanged','画布的排布或外观在计算之后已更改。');
end
if isfield(r,'liveNotes')
    assert(isequal(noteSnapshot(live),r.liveNotes),'simunanju:apply:SourceChanged', ...
        '画布的标注在计算之后已更改。');
end
off=[0 0]; if dirtyCopy, off=double(reshape(r.cloneBlockOffset,1,2)); end
[hw,before]=capture(live,[0 0]); [cw,goal]=capture(copy,off);
assert(isequaln(hw.keys.blocks,cw.keys.blocks) && ...
    isequaln(hw.keys.portCounts,cw.keys.portCounts) && ...
    isequaln(hw.keys.notes,cw.keys.notes), ...
    'simunanju:apply:Topology','块、端口或注释无法一一匹配；保留当前图。');
topologyChanged=~isequaln(hw.keys.lines,cw.keys.lines);
if topologyChanged
    assert(~(isfield(r,'restricted') && r.restricted),'simunanju:apply:Selection', ...
        '选区布局不能改变选区外线树拓扑。');
    assert(~dirtyCopy || ~any(off),'simunanju:apply:Topology', ...
        '内存图预览的偏移坐标尚不支持拓扑重建。');
    liveWiring=simunanju.ops.captureWiringState(live);
    goalWiring=rebaseWiring(simunanju.ops.captureWiringState(copy),copy,live,off);
    report.lineTreeRegrouped=true;
end
metrics=simunanju.metrics.layoutMetrics(copy); metrics.system=live;
if isfield(r,'metrics')
    agreed=r.metrics; agreed.system=live;
    assert(equalMetrics(metrics,agreed),'simunanju:apply:PreviewChanged','预览文件不再是通过门禁的结果。');
end
if isequaln(before,goal), report.reason='当前图已经与已验收结果相同'; return; end
fixed=[];
if isfield(r,'restricted') && r.restricted
    fixed=simunanju.layout.selectionGuard(live,r.eligibleBlocks);
    outside=~ismember(string(hw.keys.blocks),string(r.eligibleBlocks));
    assert(isequaln(before.pos(outside,:),goal.pos(outside,:)) && ...
        isequaln(before.orientation(outside),goal.orientation(outside)), ...
        'simunanju:apply:Selection','几何复制将移动选区外的块；保留当前图。');
end
report.movedBlocks=nnz(any(before.pos~=goal.pos,2)|~strcmp(before.orientation,goal.orientation));
if isfield(r,'routingOnly') && r.routingOnly
    assert(report.movedBlocks==0 && isequaln(before.notes,goal.notes), ...
        'simunanju:apply:Placement','仅走线结果与原图的块或注释位置不符；未写入。');
end
report.copiedNets=hw.roots;
dirty=get_param(root,'Dirty');
routeGuard=holdEditorRouting(live); %#ok<NASGU>
try
    if topologyChanged
        clearScopeLines(live);
        writeBlockFrame(hw,goal);
        % Orientation decides which side owns each pin. Apply the target
        % orientation and rows before recreating lines; otherwise a mirrored
        % block reports its endpoint on the opposite side during add_line.
        simunanju.ops.restoreWiringState(goalWiring);
        assertTopologyFrame(live,hw,goal,goalWiring);
    else
        writeFrame(hw,goal);
        assertFrame(live,hw,goal);
    end
    actual=simunanju.metrics.layoutMetrics(live);
    if ~isempty(fixed)
        assert(isequaln(fixed,simunanju.layout.selectionGuard(live,r.eligibleBlocks)), ...
            'simunanju:apply:Selection','选区外的图形或分支有变化，撤回本次写入。');
    end
    assert(isequaln(s0,simunanju.layout.diagramSignature(live))&&equalMetrics(actual,metrics), ...
        'simunanju:apply:Readback','写回后的信号或画布指标未复现通过门禁的结果。');
    if ~isempty(ctx)
        action='自动布局';
        if isfield(r,'mode') && strcmp(r.mode,'refine'), action='精修布局'; end
        if isfield(r,'mode') && strcmp(r.mode,'complete'), action='一键综合布局'; end
        if topologyChanged
            ctx.push(sprintf('%s（%s）',action,r.strategy), ...
                @() replayTopology(live,liveWiring,hw,before), ...
                @() replayTopology(live,goalWiring,hw,goal));
        else
            ctx.push(sprintf('%s（%s）',action,r.strategy), ...
                @() replay(live,hw,goal,before), @() replay(live,hw,before,goal));
        end
        report.undo=true;
    end
catch ME
    if topologyChanged
        rollbackTopology(live,liveWiring,hw,before,dirty,ME);
    else
        rollback(live,hw,before,dirty,ME);
    end
end
report.reason=sprintf('已写回 %d 个块、%d 条网络；画布几何已与已验收结果逐段核对',report.movedBlocks,report.copiedNets);
end

function [hw,f]=capture(scope,off)
search={'SearchDepth',1,'FindAll','on','FollowLinks','off','LookUnderMasks','all','IncludeCommented','on','Parent',scope};
b=find_system(scope,search{:},'Type','block'); b=b(:);
rel=cell(numel(b),1);
for k=1:numel(b), path=getfullname(b(k)); rel{k}=path(numel(scope)+2:end); end
[rel,ix]=sort(rel); b=b(ix);
hw.blocks=b; hw.keys.blocks=rel; f.orientation=params(b,'Orientation');
f.pos=reshape(cell2mat(params(b,'Position')),[],4)-[off off]; f.bg=params(b,'BackgroundColor'); f.fg=params(b,'ForegroundColor');
ports=params(b,'PortHandles'); out=cell(numel(b),1); keys=cell(numel(b),1);
for k=1:numel(b)
    ph=ports{k}; out{k}=ph.Outport(:); keys{k}=numel(out{k});
end
hw.ports=vertcat(out{:}); hw.keys.portCounts=cell2mat(keys); f.propagated=params(hw.ports,'ShowPropagatedSignals');
% SrcPortHandle on a child may describe its entire net; DstPortHandle on a
% parent includes ALL descendants. Key every existing segment by the root
% source, its own destination set, and its depth (also handles unary trunks).
roots=get_param(scope,'Lines'); rootHandles=reshape([roots.Handle],[],1); hw.roots=numel(rootHandles);
ls=find_system(scope,search{:},'Type','line'); ls=ls(:); m=numel(ls);
key=cell(m,1); pts=cell(m,1); line=zeros(m,1); depth=zeros(m,1); t=0;
cache=containers.Map('KeyType','double','ValueType','char');
for j=1:numel(rootHandles)
    root=rootHandles(j); sp=get_param(root,'SrcPortHandle'); src=endpoint(sp,scope,cache);
    stack=root; levels=0;
    while ~isempty(stack)
        l=stack(end); stack(end)=[]; z=levels(end); levels(end)=[]; t=t+1;
        assert(t<=m && strcmp(get_param(l,'Parent'),scope),'simunanju:apply:Topology','线段不属于目标层。');
        d=get_param(l,'DstPortHandle'); assert(~isempty(d),'simunanju:apply:Topology','存在未连接的线段。');
        dest=sort(arrayfun(@(p)endpoint(p,scope,cache),d(:),'UniformOutput',false));
        key{t}=jsonencode({z,src,dest}); line(t)=l; depth(t)=z; pts{t}=double(get_param(l,'Points'))-off;
        ch=get_param(l,'LineChildren'); ch=ch(ch>0); stack=[stack(:);ch(:)]; levels=[levels(:);repmat(z+1,numel(ch),1)]; %#ok<AGROW>
    end
end
assert(t==m && numel(unique(key))==m && isequal(sort(ls),sort(line)), ...
    'simunanju:apply:Topology','线树的每一段必须可唯一识别。');
[key,ix]=sort(key); hw.keys.lines=key; hw.lines=line(ix); f.points=pts(ix);
[~,hw.trunkFirst]=sort(depth(ix));
a=find_system(scope,search{:},'Type','annotation'); a=a(:); ids=cell(size(a)); pos=cell(size(a));
for k=1:numel(a)
    obj=get_param(a(k),'Object'); ids{k}=jsonencode({obj.Text,get_param(a(k),'AnnotationType')});
    q=double(obj.Position); assert(mod(numel(q),2)==0,'simunanju:apply:Annotation','不支持的注释坐标。');
    pos{k}=q-repmat(off,1,numel(q)/2);
end
% For identical texts, compare their existing rectangles too, never guess
% which duplicate was moved. A disagreement makes the whole plan ineligible.
[ids,order]=sort(ids); a=a(order); pos=pos(order);
if numel(unique(ids))<numel(ids)
    original=ids;
    for k=1:numel(ids)
        if (k>1&&strcmp(original{k},original{k-1}))||(k<numel(ids)&&strcmp(original{k},original{k+1}))
            ids{k}=jsonencode({original{k},pos{k}});
        end
    end
    [ids,order]=sort(ids); a=a(order); pos=pos(order);
end
hw.keys.notes=ids; hw.notes=a; f.notes=pos;
end

function k=endpoint(port,scope,cache)
assert(isscalar(port)&&port>0,'simunanju:apply:Topology','信号端口不能一一对应。');
if isKey(cache,port), k=cache(port); return; end
b=get_param(port,'Parent'); assert(startsWith(b,[scope '/']),'simunanju:apply:Topology','信号连接离开图层。');
k=jsonencode({b(numel(scope)+2:end),get_param(port,'PortType'),get_param(port,'PortNumber')}); cache(port)=k;
end

function v=params(h,key)
v=cell(0,1); if isempty(h), return; end
v=get_param(h(:),key); if ~iscell(v), v={v}; end; v=v(:);
end

function writeFrame(hw,f)
writeBlockFrame(hw,f);
for k=reshape(hw.trunkFirst,1,[]), setIfDifferent(hw.lines(k),'Points',f.points{k}); end
end

function writeBlockFrame(hw,f)
for k=1:numel(hw.blocks)
    b=hw.blocks(k);
    setIfDifferent(b,'Orientation',f.orientation{k});
    setIfDifferent(b,'Position',f.pos(k,:));
    setIfDifferent(b,'BackgroundColor',f.bg{k}); setIfDifferent(b,'ForegroundColor',f.fg{k});
end
for k=1:numel(hw.ports), setIfDifferent(hw.ports(k),'ShowPropagatedSignals',f.propagated{k}); end
for k=1:numel(hw.notes)
    a=get_param(hw.notes(k),'Object'); if ~isequal(double(a.Position),f.notes{k}), a.Position=f.notes{k}; end
end
end

function setIfDifferent(h,key,v)
actual=get_param(h,key); if isnumeric(actual)&&isnumeric(v), actual=double(actual); end
if ~isequal(actual,v), set_param(h,key,v); end
end

function assertFrame(scope,hw,want)
[h,actual]=capture(scope,[0 0]);
assert(isequaln(hw.keys,h.keys)&&isequaln(hw.blocks,h.blocks)&&isequaln(hw.lines,h.lines)&& ...
    isequaln(actual,want),'simunanju:apply:Readback','画布未精确复现所记录的布局。');
end

function guard=holdEditorRouting(scope)
% R2023b can defer automatic routing until AFTER the MATLAB command ends.
% Suppress it only while replaying exact vertices on an open canvas, including
% rollback. Never leave this session-wide preference changed between calls.
guard=[];
if ~strcmp(get_param(scope,'Open'),'on'),return;end
previous=get_param(0,'LineUpdate');
if strcmp(previous,'none'),return;end
guard=onCleanup(@()set_param(0,'LineUpdate',previous));
set_param(0,'LineUpdate','none');
assert(strcmp(get_param(0,'LineUpdate'),'none'),'simunanju:apply:Routing', ...
    '无法暂停编辑器的自动走线，未写入画布。');
end

function replay(scope,hw,from,to)
assertWritable(scope); assertFrame(scope,hw,from); dirty=get_param(bdroot(scope),'Dirty');
routeGuard=holdEditorRouting(scope); %#ok<NASGU>
try
    writeFrame(hw,to); assertFrame(scope,hw,to);
catch ME
    rollback(scope,hw,from,dirty,ME);
end
end

function rollback(scope,hw,before,dirty,ME)
try
    writeFrame(hw,before); assertFrame(scope,hw,before); set_param(bdroot(scope),'Dirty',dirty);
catch restoreError
    err=MException('simunanju:apply:Rollback','写回与回滚均未能验证；请不要保存，先检查当前图。');
    throw(addCause(addCause(err,ME),restoreError));
end
rethrow(ME);
end

function state=rebaseWiring(state,oldScope,newScope,off)
% A preview lives under a private model name. Rewrite endpoint keys onto the
% live model so the existing exact wiring snapshot can replay nested trees.
state.scope=newScope;
state.blocks=cellfun(@(p)rebasePath(p,oldScope,newScope),state.blocks,'UniformOutput',false);
if ~isempty(state.pos)
    state.pos=state.pos-repmat([off off],size(state.pos,1),1);
end
for k=1:numel(state.nets)
    net=state.nets{k};
    net.source=rebasePath(net.source,oldScope,newScope);
    net.traces=rebaseTrace(net.traces,oldScope,newScope,off);
    state.nets{k}=net;
end
ids=strings(numel(state.nets),1);
for k=1:numel(state.nets)
    ids(k)=string(jsonencode({state.nets{k}.source,state.nets{k}.port}));
end
[state.ids,ix]=sort(ids); state.nets=state.nets(ix);
end

function [tr,keys]=rebaseTrace(tr,oldScope,newScope,off)
tr.points=tr.points-repmat(off,size(tr.points,1),1);
if isfield(tr,'dest')
    tr.dest=rebasePath(tr.dest,oldScope,newScope);
end
if isempty(tr.children)
    keys=string(jsonencode({tr.dest,tr.kind,tr.number}));
else
    keys=strings(0,1);
    for k=1:numel(tr.children)
        [tr.children{k},keysChild]=rebaseTrace(tr.children{k},oldScope,newScope,off);
        keys=[keys(:); keysChild(:)]; %#ok<AGROW>
    end
end
keys=sort(keys(:));
tr.key=string(jsonencode(cellstr(keys)));
end

function q=rebasePath(q,oldScope,newScope)
q=char(q);
if strcmp(q,oldScope), q=newScope;
elseif startsWith(q,[oldScope '/']), q=[newScope q(numel(oldScope)+1:end)];
end
end

function assertTopologyFrame(scope,hw,want,wiring)
cur=simunanju.ops.captureWiringState(scope);
assert(isequaln(cur,wiring),'simunanju:apply:Readback', ...
    '重建后的线树拓扑、折点或元数据未精确复现目标状态。');
[now,got]=capture(scope,[0 0]);
assert(isequaln(now.keys.blocks,hw.keys.blocks) && ...
    isequaln(now.keys.portCounts,hw.keys.portCounts) && ...
    isequaln(now.keys.notes,hw.keys.notes), ...
    'simunanju:apply:Readback','块、端口或注释顺序发生变化。');
assert(isequaln(got.orientation,want.orientation) && isequaln(got.pos,want.pos) && ...
    isequaln(got.bg,want.bg) && isequaln(got.fg,want.fg) && ...
    isequaln(got.propagated,want.propagated) && isequaln(got.notes,want.notes), ...
    'simunanju:apply:Readback','块样式、位置或注释未精确复现目标状态。');
end

function replayTopology(scope,targetWiring,hw,targetFrame)
assertWritable(scope); dirty=get_param(bdroot(scope),'Dirty');
curWiring=simunanju.ops.captureWiringState(scope);
[~,curFrame]=capture(scope,[0 0]);
routeGuard=holdEditorRouting(scope); %#ok<NASGU>
try
    clearScopeLines(scope);
    writeBlockFrame(hw,targetFrame);
    simunanju.ops.restoreWiringState(targetWiring);
    assertTopologyFrame(scope,hw,targetFrame,targetWiring);
catch ME
    rollbackTopology(scope,curWiring,hw,curFrame,dirty,ME);
end
end

function rollbackTopology(scope,wiring,hw,frame,dirty,ME)
try
    clearScopeLines(scope);
    writeBlockFrame(hw,frame);
    simunanju.ops.restoreWiringState(wiring);
    assertTopologyFrame(scope,hw,frame,wiring);
    set_param(bdroot(scope),'Dirty',dirty);
catch restoreError
    err=MException('simunanju:apply:Rollback', ...
        '拓扑写回失败，且回滚未能验证；请不要保存，先检查当前图。写回：%s；回滚：%s', ...
        ME.message,restoreError.message);
    throw(addCause(addCause(err,ME),restoreError));
end
rethrow(ME);
end

function clearScopeLines(scope)
roots=get_param(scope,'Lines');
if isempty(roots), return; end
handles=reshape([roots.Handle],[],1);
for k=1:numel(handles)
    if ishandle(handles(k)), delete_line(handles(k)); end
end
end

function assertWritable(scope)
r=bdroot(scope);
assert(strcmp(get_param(r,'SimulationStatus'),'stopped'),'simunanju:apply:Running','请先停止仿真。');
assert(strcmp(get_param(r,'BlockDiagramType'),'model') && strcmp(get_param(r,'Lock'),'off'), ...
    'simunanju:apply:ProtectedScope','不修改库或锁定模型。');
while ~strcmp(scope,r)
    assert(strcmp(get_param(scope,'BlockType'),'SubSystem') && strcmp(get_param(scope,'StaticLinkStatus'),'none') && ...
        strcmp(get_param(scope,'Mask'),'off') && strcmp(get_param(scope,'Permissions'),'ReadWrite') && ...
        isempty(get_param(scope,'ReferencedSubsystem')) && strcmpi(get_param(scope,'SFBlockType'),'NONE'), ...
        'simunanju:apply:ProtectedScope','不修改链接、掩码、引用或受保护图层的内部。');
    scope=get_param(scope,'Parent');
end
end

function yes=equalMetrics(a,b)
% Segment enumeration across clones can change floating-point summation order.
n={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends', ...
    'numSignalLines','numBranchPoints','numTripleBranchings','layoutArea','totalLineLength'};
yes=true;
for i=1:numel(n)
    if ~isfield(a,n{i})||~isfield(b,n{i}), yes=false;return; end
    x=a.(n{i}); y=b.(n{i}); if abs(x-y)>32*eps(max([abs(x),abs(y),1])),yes=false;return;end
end
end

function tf=sameFile(a,b)
a=char(java.io.File(char(a)).getCanonicalPath()); b=char(java.io.File(char(b)).getCanonicalPath());
if ispc, tf=strcmpi(a,b);else,tf=strcmp(a,b);end
end
