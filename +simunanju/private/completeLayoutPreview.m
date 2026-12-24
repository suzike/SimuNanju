function r=completeLayoutPreview(scope,opts)
%COMPLETELAYOUTPREVIEW Solve on successive saved winners, never on the live graph.
% Each stage has its own stability check. Only the last admissible file leaves
% the private directory. The original diagram remains the writeback baseline.
assert(isempty(opts.Strategies),'simunanju:preview:Strategy', ...
    '综合布局使用固定阶段；请勿同时指定 Strategies。');
root=bdroot(scope); suffix=scope(numel(root)+1:end); source=get_param(root,'FileName');
[~,~,ext]=fileparts(source);
assert(strcmpi(ext,'.slx') && strcmp(get_param(root,'BlockDiagramType'),'model'), ...
    'simunanju:preview:UnsupportedModel','综合布局仅支持已保存的 SLX 模型或图形副本。');
sourceHandle=get_param(scope,'Handle'); sourceOwner=get_param(sourceHandle,'Object');
args=rmfield(opts,'OptimizeRefineHeights'); args.Mode="auto"; args.OpenPreview=false;
policy=simunanju.layout.previewPolicy(scope,args);
if ~isempty(opts.Selection),args.Selection=policy.requested;end
refineHeight=opts.OptimizeRefineHeights;
if isempty(refineHeight),refineHeight=policy.optimizeHeight;end
assert(isscalar(refineHeight) && (islogical(refineHeight) || isnumeric(refineHeight)) && ...
    isreal(refineHeight) && ismember(refineHeight,[0 1]),'simunanju:preview:Heights','精修块高选项必须为标量 true 或 false。');
checksum=Simulink.getFileChecksum(source);
[sem,geo,branches]=simunanju.layout.diagramSignature(scope);
sourceNotes=noteSnapshot(scope);
names=strings(0,1); if policy.restricted,names=policy.names;end
style=struct(); if opts.ApplyStyle && ~isempty(policy.names),style=opts.Style;end
[appearance,expected]=simunanju.layout.styleSnapshot(scope,names,style);
outside=[];
if policy.restricted && ~isempty(names),outside=simunanju.layout.selectionGuard(scope,names);end
work=tempname; [ok,msg,id]=mkdir(work); assert(ok && isempty(id),'simunanju:preview:Output','%s',msg);
cleanup=onCleanup(@()rmdir(work,'s'));
args.OutputDir=string(work);
% A stage publishes just the SLX. Later stages also need the original primary
% dictionary beside it. Never put a dictionary in the user's output folder.
dd=get_param(root,'DataDictionary');
if ~isempty(dd)
    src=fullfile(fileparts(source),dd);
    if ~isfile(src),src=dd;end
    [~,base,ext]=fileparts(src);
    assert(isfile(src),'simunanju:preview:ExternalContext','模型引用的数据字典不可读：%s',dd);
    [ok,msg]=copyfile(src,fullfile(work,[base ext]));assert(ok,'simunanju:preview:ExternalContext','%s',msg);
end
stages=["auto","joint-terminals","refine"]; labels=["自动布局","端点联合优化","精修布局"];
at=scope; winner=[]; routingOnly=true; totalSweeps=0; stop=false;
% Only the current accepted seed stays loaded. Replacing or clearing this
% guard releases the previous model, never the caller's diagram.
owner=[]; %#ok<NASGU>
editorSeed=false;
pinLocalized=false;
if ~isempty(policy.names) && strcmp(get_param(scope,'Open'),'on')
    if cancelled(opts)
        args.IsCancelled=@()true;
    else
        [at,owner]=matchEditor(scope,source,checksum,work,suffix,sem,geo,branches,appearance); %#ok<ASGLU>
        editorSeed=~strcmp(at,scope);
    end
end
for k=1:numel(stages)
    t=tic; args.Mode="auto"; args.Strategies=strings(1,0);
    if k==2,args.Strategies=stages(k);end
    if k==3,args.Mode="refine"; args.OptimizeBlockHeights=logical(refineHeight);end
    if ~isempty(opts.OnProgress)
        args.OnProgress=@(done,count,label)step(opts.OnProgress,k,labels(k),done,count,label);
    end
    if k==1
        skip='';
    elseif pinLocalized
        skip='标签局部修复保持其他块几何，不追加整层重排。';
    else
        if cancelled(opts),stop=true;break;end
        skip=skipReason(k,r.metrics,policy,isempty(winner) && ~isequaln(appearance,expected));
    end
    stage=struct('name',char(stages(k)),'status','skipped','strategy','','reason',skip, ...
        'metrics',[],'verified',false,'sweeps',0,'seconds',0);
    if isempty(skip)
        nv=namedargs2cell(args); part=simunanju.previewLayout(at,nv{:});
        if k==1
            r=part; r.mode='complete'; r.stages=stage([]);
            r.editorSeed=editorSeed; r.source=source; r.scope=scope; r.baseline.system=scope;
            r.optimizeRefineHeights=logical(refineHeight);
            r.accepted=false; r.file=''; r.previewScope=''; r.metrics=r.baseline;
            r.strategy=''; r.styleChanged=false; r.styleOnly=false; r.routingOnly=false; r.alreadyProcessed=false;
            if isfield(r,'previewChecksum'),r=rmfield(r,'previewChecksum');end
            r.trials=r.trials([]);
        end
        stage.verified=part.stability.verified;
        stage.sweeps=part.stability.sweeps; totalSweeps=totalSweeps+stage.sweeps;
        stage.strategy=part.strategy; stage.reason=part.reason; stage.status='retained';
        if part.cancelled || cancelled(opts)
            stop=true; stage.status='cancelled'; stage.reason='已取消';
        elseif part.accepted
            assert(part.stability.verified,'simunanju:preview:OutputMismatch','阶段结果未经稳定性复核。');
            [~,name]=fileparts(part.file);
            assert(~bdIsLoaded(name),'simunanju:preview:Collision','阶段副本已被占用。');
            h=load_system(part.file); trialOwner=onCleanup(@()close_system(h,0));
            assert(strcmp(get_param(h,'Dirty'),'off') && strcmp(get_param(h,'FileName'),part.file) && ...
                strcmp(part.previewChecksum,Simulink.getFileChecksum(part.file)) && ...
                isequaln(simunanju.metrics.layoutMetrics(part.previewScope),part.metrics), ...
                'simunanju:preview:OutputMismatch','重新打开阶段副本后，文件或实测指标已改变。');
            [take,why,candidateGeometry]=admit(part,r.baseline,r.metrics,sem,geo,branches,expected,outside,names,k);
            if take
                owner=trialOwner; %#ok<NASGU>
                winner=part; winner.styleOnly=part.styleChanged && isequaln(candidateGeometry,geo);
                winner.geometry=candidateGeometry; winner.notes=noteSnapshot(part.previewScope); at=[name suffix];
                routingOnly=routingOnly && part.routingOnly;
                r.metrics=part.metrics; stage.status='accepted';
                if isfield(part,'pinRepairLocalized') && part.pinRepairLocalized
                    pinLocalized=true;
                end
            else
                stage.reason=why;
            end
            clear trialOwner
        end
    elseif ~isempty(args.OnProgress)
        args.OnProgress(1,1,skip);
        stop=cancelled(opts);
    end
    stage.seconds=toc(t); stage.metrics=r.metrics;
    r.stages(end+1)=stage;
    r.trials(end+1)=struct('strategy',stage.name,'accepted',strcmp(stage.status,'accepted'), ...
        'reason',stage.reason,'metrics',stage.metrics,'seconds',stage.seconds,'errorId','');
    if stop,break;end
end
r.movedNotes=0; r.noteReason='';
% Last cosmetic pass is deliberately outside the three layout portfolios.
% It cannot qualify a rejected layout or move notes on a restricted canvas.
stop=stop || cancelled(opts);
if ~stop && ~isempty(winner) && ~policy.restricted && ~routingOnly && ~winner.styleOnly && ~isempty(sourceNotes)
    [adjusted,adjustedOwner,n,why]=polishNotes(winner,suffix,sem,geo,branches,expected);
    r.noteReason=why;
    if n>0
        owner=adjustedOwner; %#ok<NASGU>
        winner=adjusted; at=winner.previewScope; r.metrics=winner.metrics; r.movedNotes=n;
    end
    clear adjustedOwner
end
if ~stop && ~isempty(opts.OnProgress),opts.OnProgress(3,3,'综合布局：复核原图');end
stop=stop || cancelled(opts);
% A failed stability sweep discards that stage, not a previously verified
% winner. Report it separately; this is not a fixed point of the whole chain.
ran=~strcmp({r.stages.status},'skipped');
allVerified=~stop && all([r.stages(ran).verified]);
r.stability=struct('source','verified-stages','verified',~stop && (~isempty(winner) || allVerified), ...
    'allStagesVerified',allVerified,'sweeps',totalSweeps,'history',r.stages);
r.cancelled=stop;
if stop
    clear owner
    r.metrics=r.baseline; r.movedNotes=0; r.noteReason='';
    r.reason='已取消综合布局，没有发布中间结果。';return
end
if isempty(winner)
    clear owner
    r.reason='没有通过全部检查的改善。';
    if isempty(policy.names),r.reason='没有可处理的块。';end
else
    % Progress and model-close callbacks can change either the seed or source.
    [~,name]=fileparts(winner.file);
    assert(bdIsLoaded(name) && strcmp(get_param(name,'Dirty'),'off') && ...
        strcmp(get_param(name,'FileName'),winner.file), ...
        'simunanju:preview:OutputMismatch','已验收的临时副本被更改。');
    clear owner
    assert(~bdIsLoaded(name) && isfile(winner.file) && ...
        strcmp(winner.previewChecksum,Simulink.getFileChecksum(winner.file)), ...
        'simunanju:preview:OutputMismatch','关闭副本后验收结果已改变。');
end
% Check the original handle first: a callback can delete a subsystem or
% close and reload the same file, leaving the old path and checksum valid.
assert(bdIsLoaded(root) && ishandle(sourceHandle) && strcmp(getfullname(sourceHandle),scope) && ...
    isequal(get_param(scope,'Object'),sourceOwner) && strcmp(get_param(root,'Dirty'),'off') && ...
    strcmp(get_param(root,'FileName'),source) && strcmp(get_param(root,'SimulationStatus'),'stopped') && ...
    isfile(source) && strcmp(checksum,Simulink.getFileChecksum(source)), ...
    'simunanju:preview:SourceChanged','综合布局期间原图已关闭、替换或更改，没有发布副本。');
[sEnd,gEnd,bEnd]=simunanju.layout.diagramSignature(scope);
assert(isequaln(sEnd,sem) && isequaln(geo,gEnd) && isequaln(bEnd,branches) && ...
    isequaln(simunanju.layout.styleSnapshot(scope),appearance) && isequaln(noteSnapshot(scope),sourceNotes), ...
    'simunanju:preview:SourceChanged','综合布局期间输入已变化，没有发布副本。');
if isempty(winner),return;end
if ~isfolder(opts.OutputDir),[ok,msg]=mkdir(opts.OutputDir);assert(ok,'simunanju:preview:Output','%s',msg);end
[ok,attr]=fileattrib(char(opts.OutputDir));assert(ok,'simunanju:preview:Output','输出目录无效。');
dest=fullfile(attr.Name,[name '.slx']); assert(~isfile(dest),'simunanju:preview:Collision','不能覆盖已有文件。');
[ok,msg]=movefile(winner.file,dest);assert(ok,'simunanju:preview:Publish','%s',msg);
r.accepted=true; r.file=dest; r.previewScope=at; r.strategy='complete';
r.sourceChecksum=checksum; r.previewChecksum=winner.previewChecksum;
r.liveGeometry=geo; r.liveStyle=appearance; r.liveNotes=sourceNotes;
r.routingOnly=routingOnly; r.styleChanged=~isequaln(appearance,expected); r.styleOnly=winner.styleOnly;
r.reason=['已采用：' strjoin({r.stages(strcmp({r.stages.status},'accepted')).strategy},' → ')];
r.previewGeometry=winner.geometry; r.previewNotes=winner.notes; r.previewStyle=expected;
r.previewDisplay='closed';
if opts.OpenPreview
    assert(~bdIsLoaded(name),'simunanju:preview:Collision','预览名称已被占用。');
    r.previewDisplay=showCompletePreview(r,load_system(dest));
end
end

function [out,owner,n,why]=polishNotes(winner,suffix,sem,original,branches,style)
% Only a translated text box may differ. Keep the prior file untouched even
% if an editor refits rich text, changes a branch, or rejects a position.
out=[]; owner=[]; n=0; why='';
geometry=winner.geometry;
if isequaln(geometry.positions,original.positions) && isequaln(geometry.orientations,original.orientations),return;end
[~,token]=fileparts(tempname); name=['snj_preview_' token(end-11:end)];
file=fullfile(fileparts(winner.file),[name '.slx']); scope=[name suffix];
assert(~bdIsLoaded(name) && isempty(which(name)) && ~isfile(file),'simunanju:preview:Collision','标注副本名称已被占用。');
[ok,msg]=copyfile(winner.file,file);assert(ok,'simunanju:preview:Copy','%s',msg);
assert(strcmp(winner.previewChecksum,Simulink.getFileChecksum(file)),'simunanju:preview:OutputMismatch','标注处理前副本已更改。');
h=load_system(file); guard=onCleanup(@()close_system(h,0));
assert(strcmp(get_param(h,'FileName'),file) && strcmp(get_param(h,'Dirty'),'off') && ...
    matches(scope,sem,geometry,branches,style) && isequal(noteSnapshot(scope),noteSnapshot(winner.previewScope)), ...
    'simunanju:preview:OutputMismatch','标注处理前的副本与已验收结果不一致。');
try
    count=simunanju.layout.clearNoteCollisions(scope);
    if count==0,return;end
    goal=noteSnapshot(scope);
    save_system(h,'SaveDirtyReferencedModels','off','SaveModelWorkspace','off'); clear guard
catch err
    why=['标注调整失败，保留原排布：' err.message];return
end
assert(~bdIsLoaded(name),'simunanju:preview:Collision','标注副本已被占用。');
h=load_system(file); guard=onCleanup(@()close_system(h,0));
q=winner.metrics; q.system=scope;
if ~strcmp(get_param(h,'Dirty'),'off') || ~matches(scope,sem,geometry,branches,style) || ...
        ~isequal(noteSnapshot(scope),goal) || ~isequaln(simunanju.metrics.layoutMetrics(scope),q)
    why='标注调整在重开后未精确复现，保留原排布。';return
end
out=winner; out.file=file; out.previewScope=scope; out.metrics=q; out.notes=goal;
out.previewChecksum=Simulink.getFileChecksum(file); owner=guard; n=count;
end

function [at,owner]=matchEditor(scope,source,checksum,work,suffix,sem,geo,branches,appearance)
% Opening an R2023b diagram can split a branch, redistribute its labels or
% reroute it without changing Dirty. Never save the caller to capture this.
% Only open a disposable copy if a normal load did not reproduce the canvas.
at=scope; owner=[];
[~,token]=fileparts(work); name=['snj_canvas_' token(end-11:end)];
file=fullfile(work,[name '.slx']); copy=[name suffix];
assert(~bdIsLoaded(name) && isempty(which(name)) && ~isfile(file),'simunanju:preview:Collision','临时模型已被占用。');
[ok,msg]=copyfile(source,file);assert(ok,'simunanju:preview:Copy','%s',msg);
assert(strcmp(checksum,Simulink.getFileChecksum(file)),'simunanju:preview:SourceChanged','复制期间原图已更改。');
fileattrib(file,'+w');
h=load_system(file); guard=onCleanup(@()close_system(h,0));
assert(strcmp(get_param(h,'FileName'),file),'simunanju:preview:Collision','不能使用同名模型。');
set_param(h,'PreSaveFcn','','PostSaveFcn','','CloseFcn','');
if matches(copy,sem,geo,branches,appearance),return;end
% Do not open a protected scope, follow a library link, or invoke a custom
% subsystem OpenFcn as part of the recovery.
cur=scope;
while ~strcmp(cur,bdroot(scope))
    assert(strcmp(get_param(cur,'BlockType'),'SubSystem') && strcmp(get_param(cur,'Mask'),'off') && ...
        strcmp(get_param(cur,'StaticLinkStatus'),'none') && isempty(get_param(cur,'OpenFcn')) && ...
        strcmpi(get_param(cur,'SFBlockType'),'NONE') && strcmp(get_param(cur,'Permissions'),'ReadWrite') && ...
        isempty(get_param(cur,'ReferencedSubsystem')) && strcmp(get_param(cur,'Variant'),'off'), ...
        'simunanju:preview:ProtectedScope','不能为此图层重现编辑器分支。');
    cur=get_param(cur,'Parent');
end
live=simunanju.layout.selectionGuard(scope,strings(0,1));
open_system(copy,'window');
assert(matches(copy,sem,geo,branches,appearance) && ...
    isequaln(live,simunanju.layout.selectionGuard(copy,strings(0,1))), ...
    'simunanju:preview:CopyMismatch','副本无法复现当前画布的分支、标注或信号属性，原图未改动。');
save_system(h,'SaveDirtyReferencedModels','off','SaveModelWorkspace','off'); clear guard
assert(~bdIsLoaded(name),'simunanju:preview:Collision','临时画布已被占用。');
h=load_system(file); owner=onCleanup(@()close_system(h,0));
assert(strcmp(get_param(h,'Dirty'),'off') && matches(copy,sem,geo,branches,appearance) && ...
    isequaln(live,simunanju.layout.selectionGuard(copy,strings(0,1))), ...
    'simunanju:preview:CopyMismatch','重新加载的临时画布与原图不一致。');
at=copy;
end

function same=matches(scope,sem,geo,~,appearance)
% Branch handles are an internal routing partition and may be regrouped by
% fan-out optimisation. Geometry carries the exact verified polylines, while
% semantic already carries every endpoint and net metadata record.
[s,g]=simunanju.layout.diagramSignature(scope);
same=isequaln(s,sem) && isequaln(g,geo) && ...
    isequaln(appearance,simunanju.layout.styleSnapshot(scope));
end

function [ok,why,g]=admit(part,original,seed,sem,geo,branches,expected,outside,names,k)
% The stage already passed its specific gate against its own input. Never
% apply a terminal-only rule to the pre-Auto scatter; use the ordinary gate
% for cumulative quality and protect the previous winner from later losses.
[s,g,b]=simunanju.layout.diagramSignature(part.previewScope);
assert(isequaln(s,sem) && isequaln(simunanju.layout.styleSnapshot(part.previewScope),expected), ...
    'simunanju:preview:OutputMismatch','阶段副本的语义或样式已变化。');
if ~isempty(outside)
    assert(isequaln(outside,simunanju.layout.selectionGuard(part.previewScope,names)), ...
        'simunanju:preview:OutputMismatch','阶段副本改变了选区外几何。');
end
ok=false; sameGeometry=isequaln(g,geo);
% A line tree is an internal routing partition. Rebuilding it as nested
% branches preserves the source/destination ports and net metadata already
% verified in `s`; exact child partition and segment count are not semantics.
q=part.metrics;
if k>1 && (q.numBends>seed.numBends || q.totalTooSmallLineLineDistance>seed.totalTooSmallLineLineDistance || ...
        q.numSelfCrossingFeedbackLoops>seed.numSelfCrossingFeedbackLoops)
    why='折弯、过近线长或反馈自交增加，保留上一步。';return
end
[ok,why]=simunanju.metrics.qualityGate(original,q);
if ~ok && part.styleChanged && sameGeometry && strcmp(why,'no measurable improvement'),ok=true;end
end

function why=skipReason(k,q,policy,styleChange)
why='';
if isempty(policy.names)
    why='没有可处理的块。';
elseif k==2
    if policy.restricted,why='选区或排除块限制，不移动整层端点。';
    elseif q.numBlocks<3 || q.numBlocks>120 || q.numSignalLines>240 || q.numCrossings==0 || ...
            q.numBlockOverlaps || q.numLinesCrossingBlocks || q.numNonOrthogonalSegments || ~isfinite(q.numSelfCrossingFeedbackLoops)
        why='无需端点调整或超出端点搜索范围。';
    elseif any(policy.modes=="axis-flow"),why='保留已有信号方向。';
    end
elseif ~styleChange && ~q.numBlockOverlaps && ~q.numLinesCrossingBlocks && ~q.numNonOrthogonalSegments && ...
        ~q.numCrossings && ~q.numBends && ~q.totalTooSmallLineLineDistance && ~q.numBranchPoints
    why='已无交叉、折弯、分支或几何缺陷。';
end
end

function step(f,k,title,done,count,label)
f(k-1+done/max(1,count),3,sprintf('%s：%s',title,label));
end
function tf=cancelled(opts)
tf=~isempty(opts.IsCancelled) && opts.IsCancelled();
end
