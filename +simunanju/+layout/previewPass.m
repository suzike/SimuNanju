function report = previewPass(system,opts)
%PREVIEWPASS Internal single sweep on disposable copies of one saved diagram.
% The public previewLayout performs the forced stability check before publication.
arguments
    system
    opts.OutputDir (1,1) string = string(fullfile(tempdir,'SimuNanjuPreviews'))
    opts.OpenPreview (1,1) logical = true
    opts.Mode (1,1) string = ""
    opts.Selection = strings(0,1)   % direct-child names or source handles; empty means whole layer
    opts.IncludeBlocksWithoutPorts (1,1) logical = true
    opts.OptimizeBlockHeights = []  % default true for both actions; false freezes sizes
    opts.RefineMaxShift (1,1) double {mustBeInteger,mustBeNonnegative,mustBeLessThanOrEqual(opts.RefineMaxShift,30)} = 12
    opts.Style (1,1) struct = struct()
    opts.ApplyStyle (1,1) logical = true % no effect unless Style contains fields
    opts.Strategies (1,:) string = strings(1,0)
    opts.HGap (1,1) double {mustBeFinite,mustBePositive} = 70
    opts.VGap (1,1) double {mustBeFinite,mustBePositive} = 40
    opts.NodeGap (1,1) double {mustBeFinite} = -1
    opts.PortMargin (1,1) double {mustBeFinite,mustBePositive} = 80
    opts.OrderIterations (1,1) double {mustBeInteger,mustBeNonnegative} = 8
    opts.OnProgress = []    % (completed,total,strategy), optional; no UI for API calls
    opts.IsCancelled = []   % () -> logical scalar
end
for cb={opts.OnProgress,opts.IsCancelled}
    assert(isempty(cb{1}) || isa(cb{1},'function_handle'),'simunanju:preview:Callback','Expected a function handle or [].');
end
scope = getfullname(get_param(system,'Handle')); root = bdroot(scope);
if ~strcmp(get_param(root,'SimulationStatus'),'stopped')
    error('simunanju:preview:Running','请先停止仿真。');
end
file = get_param(root,'FileName');
if ~isfile(file) || strcmp(get_param(root,'Dirty'),'on')
    error('simunanju:preview:Unsaved','请先自行保存模型或另存为 SLX 副本；不会自动保存或覆盖当前编辑。');
end
[~,~,ext] = fileparts(file);
if ~strcmpi(ext,'.slx') || ~strcmp(get_param(root,'BlockDiagramType'),'model')
    error('simunanju:preview:UnsupportedModel','仅支持已保存的 SLX 模型，不修改库或其他格式。');
end
policy=simunanju.layout.previewPolicy(scope,opts);
opts.OptimizeBlockHeights=policy.optimizeHeight;
style=opts.Style; if ~opts.ApplyStyle,style=struct();end
names=strings(0,1); if policy.restricted,names=policy.names;end
% A shared data dictionary must still be readable; model callbacks are part of
% normal load behavior. Preview copies clear save/close hooks so publishing a
% copy never replays project save hooks.
dd=get_param(root,'DataDictionary');
if ~isempty(dd)
    ddFile=char(dd);
    if ~isfile(ddFile), ddFile=fullfile(fileparts(file),ddFile); end
    [found,attr]=fileattrib(ddFile);
    if ~(found && isscalar(attr) && ~attr.directory)
        error('simunanju:preview:ExternalContext','模型引用的数据字典不可读：%s',dd);
    end
end
cur = scope;
while ~strcmp(cur,root)
    if ~strcmp(get_param(cur,'BlockType'),'SubSystem') || ~strcmp(get_param(cur,'LinkStatus'),'none') || strcmp(get_param(cur,'Mask'),'on')
        error('simunanju:preview:ProtectedScope','只能预览普通子系统；不能进入掩码、库链接或非子系统块。');
    end
    cur = get_param(cur,'Parent');
end
suffix = scope(numel(root)+1:end);
sourceChecksum = Simulink.getFileChecksum(file);
% Compare an unseeded routing polish with the actual source tree, not a
% second fingerprint of the freshly loaded trial. This also catches any
% branch changes introduced by loading the renamed copy.
sourceBranches=[];
if any(ismember(policy.modes,["fan-two-sided","quiet-channels","joint-terminals","pin-repair"]))
    [originalSemantic,originalGeometry,sourceBranches]=simunanju.layout.diagramSignature(scope);
else
    [originalSemantic,originalGeometry]=simunanju.layout.diagramSignature(scope);
end
baseline = simunanju.metrics.layoutMetrics(scope);
report = struct('source',file,'scope',scope,'release',version('-release'),'accepted',false,'cancelled',false, ...
    'kind','full-model','mode',policy.mode,'selection',policy.requested,'eligibleBlocks',policy.names, ...
    'excludedBlocks',policy.excluded,'restricted',policy.restricted,'optimizeBlockHeights',policy.optimizeHeight, ...
    'styleChanged',false,'routingOnly',false,'reason','','strategy','','baseline',baseline,'metrics',baseline,'file','','previewScope','', ...
    'pinRepairLocalized',false, ...
    'trials',struct('strategy',{},'accepted',{},'reason',{},'metrics',{},'seconds',{},'errorId',{}));
if isempty(policy.names)
    report.reason='当前作用范围没有可处理的块；未发布副本。'; return
end
contract=struct('semantic',originalSemantic,'geometry',originalGeometry,'policy',policy,'style',style,'names',names);
contract.sourceBranches=sourceBranches;
[contract.sourceStyle,contract.expectedStyle]=simunanju.layout.styleSnapshot(scope,names,style);
contract.wantsStyle=~isequaln(contract.sourceStyle,contract.expectedStyle);
if policy.restricted,contract.fixed=simunanju.layout.selectionGuard(scope,names);end
if ~isfolder(opts.OutputDir), [ok,msg]=mkdir(opts.OutputDir); assert(ok,'simunanju:preview:Output','%s',msg); end
[ok,attr] = fileattrib(char(opts.OutputDir)); assert(ok,'simunanju:preview:Output','Invalid output directory.');
outDir = attr.Name;
runDir = tempname(outDir); [ok,msg]=mkdir(runDir); assert(ok,'simunanju:preview:Output','%s',msg);
% A referenced data dictionary lives beside the source model. Trial copies run
% from runDir, so carry the primary dictionary there before any copy is loaded.
dd=get_param(root,'DataDictionary');
if ~isempty(dd)
    ddFile=char(dd);
    if ~isfile(ddFile), ddFile=fullfile(fileparts(file),char(dd)); end
    if ~isfile(ddFile)
        error('simunanju:preview:ExternalContext','模型引用的数据字典不可读：%s',dd);
    end
    [~,ddName,ddExt]=fileparts(ddFile);
    ddDest=fullfile(runDir,[ddName ddExt]);
    if ~strcmpi(ddFile,ddDest)
        [ok,msg]=copyfile(ddFile,ddDest); assert(ok,'simunanju:preview:ExternalContext','%s',msg);
    end
    % Published previews live in outDir and later sweeps load them from there.
    ddOut=fullfile(outDir,[ddName ddExt]);
    if ~strcmpi(ddFile,ddOut) && ~isfile(ddOut)
        [ok,msg]=copyfile(ddFile,ddOut); assert(ok,'simunanju:preview:ExternalContext','%s',msg);
    end
end
[~,uid] = fileparts(tempname); uid = regexprep(uid,'[^a-zA-Z0-9]','');
modelName = ['snj_preview_' uid(max(1,end-11):end)];
assert(~bdIsLoaded(modelName) && isempty(which(modelName)),'simunanju:preview:Collision','Preview name already exists.');
trialFile = fullfile(runDir,[modelName '.slx']);
cleanRun = onCleanup(@() cleanScratch(trialFile,runDir));
finalFile = fullfile(outDir,[modelName '.slx']);
assert(~isfile(finalFile),'simunanju:preview:Collision','Output already exists.');
bestKey = []; modes = policy.modes;
% Do not walk the channel bank for a scope that never runs those candidates.
bankModes=["channel-lanes","channel-keep-fit","channel-routed","channel-fit","channel-branches"];
bankOk=false;
if any(ismember(modes,bankModes))
    try
        bankOk=simunanju.layout.channelLanes(scope,struct('Probe',true));
    catch
        bankOk=false;
    end
end
if any(modes=="virtual-flow") && ~policy.restricted
    g=simunanju.layout.buildGraph(scope);
    contract.links=simunanju.layout.virtualLinks(g);
    % Use relative names rather than assuming the copy enumerates blocks identically.
    contract.linkNames=extractAfter(string(g.blocks(:)),strlength(scope)+1);
end
for i = 1:numel(modes)
    mode=modes(i); notify(opts,i-1,numel(modes),mode);
    if cancelled(opts), report.cancelled=true; break; end
    t=tic;
    inputFile=file; expectedChecksum=sourceChecksum; seed=baseline; seedName='原图';
    if mode=="pin-repair" && (seed.numSignalLines==0 || ...
            (seed.numBlockOverlaps==0 && seed.numLinesCrossingBlocks==0 && seed.numBends==0 && seed.numNonOrthogonalSegments==0))
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','没有需要处理的连线或标签冲突。','metrics',[],'seconds',0,'errorId','');
        continue
    end
    if mode=="terminal-polish" && ~isempty(bestKey)
        % Don't alter the trajectory of the multi-sweep solver. A locally
        % improved *intermediate* seed can prevent a much better later sweep.
        % Try this only on a layer for which no normal candidate has won.
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','本轮已有更优排布；在布局稳定后再局部拉直。','metrics',[],'seconds',0,'errorId','');
        continue
    end
    if ismember(mode,["best-local","fan-trunks","fan-two-sided","quiet-channels","joint-terminals","compact-outer","spread-parallels"]) && ~isempty(bestKey)
        inputFile=fullfile(runDir,'winner.slx'); expectedChecksum=Simulink.getFileChecksum(inputFile);
        seed=report.metrics; seedName=report.strategy;
    end
    % Both refine trials start from the same source (not the best-so-far).
    % With no overlapping pair the repair search cannot move anything; its
    % only operation, straightenDetours, was already tried by refine-routing.
    % A standalone refine-overlaps must still get its chance to shorten wires.
    % Metrics allow 0.5 px; the repair loop uses strict rectangle intersection.
    if mode=="refine-overlaps" && seed.numBlockOverlaps==0 && any(modes(1:i-1)=="refine-routing") && ...
            size(originalGeometry.positions,1)==seed.numBlocks && ...
            all(originalGeometry.positions==fix(originalGeometry.positions),'all')
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','没有重叠，已在 refine-routing 检查过同一组绕线。','metrics',[],'seconds',toc(t),'errorId','');
        continue
    end
    if mode=="fan-trunks" && seed.numBranchPoints==0
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','当前候选没有分支，不需要重建扇出干线。','metrics',[],'seconds',toc(t),'errorId','');
        continue
    end
    if mode=="fan-two-sided" && (seed.numBlocks>200 || seed.numSignalLines>512 || ...
            seed.numCrossings==0 || seed.numBranchPoints==0 || ...
            seed.numBlockOverlaps>0 || seed.numNonOrthogonalSegments>0 || seed.numLinesCrossingBlocks>0)
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','双侧布线仅处理无重叠、无穿块、全正交且存在交叉的分支图。','metrics',[],'seconds',toc(t),'errorId','');
        continue
    end
    if ismember(mode,["sift","sift-ports","port-chains","port-chains-by-signal","terminal-polish","feedback-lanes","tight-rows","fan-two-sided","virtual-flow","quiet-channels","joint-terminals"]) && policy.restricted
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','此排序器需要完整图层；不修改选区外的几何。','metrics',[],'seconds',toc(t),'errorId','');
        continue
    end
    if mode=="virtual-flow" && isempty(contract.links.tags) && isempty(contract.links.bus)
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','未找到可确认的本层标签或具名总线关系。','metrics',[],'seconds',toc(t),'errorId','');
        continue
    end
    if mode=="joint-terminals" && (seed.numBlocks<3 || seed.numBlocks>120 || seed.numSignalLines>240 || ...
            seed.numCrossings==0 || seed.numBlockOverlaps || seed.numLinesCrossingBlocks || ...
            seed.numNonOrthogonalSegments || ~isfinite(seed.numSelfCrossingFeedbackLoops))
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','端点联合排布仅处理预算内、有交叉且无重叠、穿块或斜线的完整图层。','metrics',[],'seconds',toc(t),'errorId','');
        continue
    end
    if mode=="quiet-channels" && (seed.numBlocks>200 || seed.numSignalLines>320 || ...
            seed.numBlockOverlaps>0 || seed.numLinesCrossingBlocks>0 || ...
            seed.numNonOrthogonalSegments>0 || (seed.numCrossings==0 && seed.totalTooSmallLineLineDistance==0))
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','无需通道调整，或当前图尚有重叠、穿块或斜线。','metrics',[],'seconds',toc(t),'errorId','');
        continue
    end
    if mode=="terminal-polish" && seed.numBends==0 && seed.numBranchPoints==0
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','无折弯和分叉，不需要局部拉直。','metrics',[],'seconds',toc(t),'errorId','');
        continue
    end
    if ismember(mode,["port-chains","port-chains-by-signal"])
        [fits,why]=simunanju.layout.portChainOrder(scope,struct('Probe',true,'BySignal',mode=="port-chains-by-signal"));
        if ~fits
            report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
                'reason',['不适用：' char(why)],'metrics',[],'seconds',toc(t),'errorId','');
            continue
        end
    end
    if ismember(mode,bankModes) && ~bankOk
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','不适用：未识别出独立输入通道的汇聚结构（预检）','metrics',[],'seconds',0,'errorId','');
        continue
    end
    if mode=="best-local" && isfield(seed,'numBlockOverlaps') && seed.numBlockOverlaps==0
        report.trials(end+1)=struct('strategy',char(mode),'accepted',false, ...
            'reason','不需要局部修整：没有块重叠（预检）','metrics',[],'seconds',0,'errorId','');
        continue
    end
    [ok,msg]=copyfile(inputFile,trialFile); assert(ok,'simunanju:preview:Copy','%s',msg);
    assert(strcmp(expectedChecksum,Simulink.getFileChecksum(trialFile)), ...
        'simunanju:preview:SourceMismatch','基线文件在复制过程中发生改变；没有发布副本。');
    contract.fromWinner=~isempty(bestKey);
    trial=measureTrial(trialFile,modelName,suffix,mode,opts,contract,baseline,seed,bestKey);
    if mode=="best-local", trial.reason=[seedName ' → 局部修整：' trial.reason]; end
    if mode=="fan-trunks", trial.reason=[seedName ' → 扇出干线：' trial.reason]; end
    trial.seconds=toc(t);
    localTagFix=false;
    if trial.accepted && mode=="pin-repair"
        token=regexp(trial.reason,'按实际引脚对齐\s*(\d+)\s*个标签','tokens','once');
        localTagFix=~isempty(token)&&str2double(token{1})>0;
    end
    if trial.accepted
        v=trial.metrics;
        key=simunanju.metrics.rankingKey(baseline,v);
        if better(key,bestKey)
            [ok,msg]=copyfile(trialFile,fullfile(runDir,'winner.slx')); assert(ok,'simunanju:preview:Copy','%s',msg);
            % A polishing strategy can inherit a placement from this sweep.
            report.routingOnly=ismember(mode,["quiet-channels","fan-two-sided","fan-trees","compact-outer"]) && ...
                (~contract.fromWinner || report.routingOnly);
            bestKey=key; report.metrics=v; report.strategy=char(mode);
            if localTagFix, report.pinRepairLocalized=true; end
        end
    end
    report.trials(end+1)=trial; if isfile(trialFile), delete(trialFile); end
    % A displaced Goto/From repair is deliberately local: once a label was
    % actually moved to clear a collision, do not let a broader portfolio
    % candidate move the fixed peer or unrelated blocks in the same sweep.
    if localTagFix && strcmp(report.strategy,'pin-repair'), break; end
    if cancelled(opts), report.cancelled=true; break; end
end
if ~report.cancelled
    notify(opts,numel(modes),numel(modes),"校验源模型"); report.cancelled=cancelled(opts);
end
if report.cancelled, report.metrics=baseline; report.strategy=''; end
[checkSemantic,checkGeometry]=simunanju.layout.diagramSignature(scope);
if ~isequaln(originalSemantic,checkSemantic) || ~isequaln(originalGeometry,checkGeometry) || ...
        ~isequaln(simunanju.layout.styleSnapshot(scope),contract.sourceStyle) || ...
        ~strcmp(get_param(root,'Dirty'),'off') || ~strcmp(sourceChecksum,Simulink.getFileChecksum(file))
    error('simunanju:preview:SourceChanged','预览期间源模型发生了变化；不发布旧预览。');
end
if isempty(bestKey) && ~report.cancelled
    report.reason='没有候选通过质量门；未发布副本。';
end
if ~isempty(bestKey) && ~report.cancelled
    [ok,msg] = movefile(fullfile(runDir,'winner.slx'),finalFile); assert(ok,'simunanju:preview:Publish','%s',msg);
    report.accepted = true; report.styleChanged=contract.wantsStyle; report.file = finalFile; report.previewScope = [modelName suffix];
    report.reason = report.trials(find(strcmp({report.trials.strategy},report.strategy),1)).reason;
    if opts.OpenPreview
        load_system(finalFile); open_system(report.previewScope,'window');
        set_param(report.previewScope,'ZoomFactor','FitSystem');
    end
end
end

function trial=measureTrial(file,model,suffix,mode,opt,c,baseline,seed,bestKey)
trial=struct('strategy',char(mode),'accepted',false,'reason','','metrics',[],'seconds',NaN,'errorId','');
applyNote='';   % graphical normalisation reported by applyCandidate, if any
probe=load_system(file); sanitizeCallbacks(probe); cleanup=onCleanup(@() closeOwned(probe)); scope=[model suffix]; semantic=c.semantic;
% The caller asserts the trial copy's file checksum equals the pass input, and
% that input's semantic signature and selection guard were verified when it was
% published. Re-reading them here is redundant; the judge re-checks after edits.
% Isolate failures in optional algorithms, not failures to establish the baseline.
try
    if mode=="terminal-polish"
        c.polishSeed=seed;
        [changed,applyNote]=simunanju.layout.tidyTerminals(scope);
        if ~changed,trial.reason=applyNote;return;end
    elseif mode=="beam-route"
        [~,detail]=simunanju.metrics.layoutMetrics(scope);
        scene=simunanju.layout.sceneModel(scope);
        movable=true(numel(detail.lines),1);
        % Keep the line tree and both endpoints fixed, while allowing every
        % movable limb to choose its first clear ray. Restricting this to
        % branch children leaves avoidable doglegs on ordinary single limbs.
        freeStart=true(numel(detail.lines),1);
        [plan,beam]=simunanju.layout.beamRouteSearch(detail.points,detail.tree,scene.obstacleIndex.rects, ...
            'Movable',movable,'FreeStart',freeStart,'IsCancelled',opt.IsCancelled);
        if beam.cancelled,trial.reason='已取消';return;end
        if ~beam.changed,trial.reason='没有找到联合走线改善。';return;end
        for k=1:numel(detail.lines)
            if isempty(plan{k}),continue;end
            set_param(detail.lines(k),'Points',plan{k});
            if ~isequal(get_param(detail.lines(k),'Points'),plan{k})
                trial.reason='实际折点与联合走线计划不一致。';return
            end
        end
        changed=true; applyNote=sprintf('联合走线：交叉 %g→%g，折弯 %g→%g，过近线长 %.1f→%.1f', ...
            beam.before(1),beam.after(1),beam.before(2),beam.after(2),beam.before(3),beam.after(3));
    elseif mode=="spread-parallels"
        [changed,applyNote]=simunanju.layout.separateCloseParallels(scope,opt.IsCancelled);
        if ~changed,trial.reason=applyNote;return;end
    elseif mode=="feedback-lanes"
        fb=simunanju.layout.routeFeedbackLeaves(scope);
        if fb.changed==0,trial.reason='不适用：没有可安全下移的反馈网络';return;end
        changed=true; applyNote=sprintf('反馈环下移 %d 条（回退 %d）',fb.changed,fb.reverted);
    elseif ismember(mode,["port-chains","port-chains-by-signal"])
        opt.BySignal=(mode=="port-chains-by-signal");
        [changed,applyNote]=simunanju.layout.portChainOrder(scope,opt);
        if ~changed, trial.reason=char(applyNote); return; end
    elseif mode=="axis-flow"
        [applicable,note]=simunanju.layout.layoutAlongFlow(scope,c.names,opt);
        if ~applicable,trial.reason=['不适用：' note];return;end
    elseif startsWith(mode,"selection-")
        simunanju.layout.selectedLayout(scope,c.names,mode,opt);
    elseif mode=="refine-align"
        simunanju.layout.refineAlignment(scope,c.names,opt);
    elseif ismember(mode,["refine-height-fit","height-fit"])
        if ~c.policy.optimizeHeight,trial.reason='已关闭块高优化';return;end
        simunanju.layout.fitPortHeights(scope,c.names);
    elseif mode=="style-only"
        if ~c.wantsStyle, trial.reason='没有需要改变的样式';return;end
    elseif mode=="virtual-flow"
        opt.links=c.links; opt.linkNames=c.linkNames;
        applyNote=applyCandidate(scope,mode,opt,c.policy.restricted);
    elseif ismember(mode,["fan-two-sided","quiet-channels","joint-terminals","compact-outer"])
        if c.fromWinner
            [~,c.seedGeometry,c.seedBranches]=simunanju.layout.diagramSignature(scope);
        else
            c.seedGeometry=c.geometry; c.seedBranches=c.sourceBranches;
        end
        c.polishSeed=seed;
        if mode=="joint-terminals"
            [changed,applyNote]=simunanju.layout.jointTerminals(scope,opt.IsCancelled);
        elseif mode=="quiet-channels"
            [changed,applyNote]=simunanju.layout.quietChannels(scope,opt.IsCancelled);
        elseif mode=="compact-outer"
            [changed,applyNote]=simunanju.layout.compactOuterLanes(scope,opt.IsCancelled);
        else
            [changed,applyNote]=simunanju.layout.routeTwoSidedFans(scope,opt.IsCancelled);
        end
        if ~changed,trial.reason=applyNote;return;end
    elseif mode=="pin-repair"
        [plan,applyNote]=simunanju.layout.pinRepair(scope,c.policy.names,c.policy.mode,opt.RefineMaxShift,opt.IsCancelled);
        if isempty(plan),trial.reason=char(applyNote);return;end
        c.fromWinner=false; c.seedGeometry=c.geometry; c.seedBranches=c.sourceBranches;
        for k=1:numel(plan.blocks)
            set_param(plan.blocks(k),'Position',plan.positions(k,:));
            if ~isequal(get_param(plan.blocks(k),'Position'),plan.positions(k,:))
                trial.reason='标签位置被编辑器取整，保留其他候选。';return
            end
        end
        for k=1:numel(plan.lines)
            line=plan.lines(k); q=plan.points{k};
            if ~ishandle(line),trial.reason='移动标签后分支已改变。';return;end
            p=get_param(line,'Points');
            if ~isequal(p([1 end],:),q([1 end],:)),trial.reason='实际引脚或分叉点与计划不一致。';return;end
            set_param(line,'Points',q);
            if ~isequal(get_param(line,'Points'),q),trial.reason='实际折点与计划不一致。';return;end
        end
    elseif mode=="fan-trunks"
        [~,c.seedGeometry]=simunanju.layout.diagramSignature(scope);
        if c.policy.restricted, allowed=c.names; else, allowed=strings(0,1); end
        rebuilt=simunanju.layout.routeFanTrunks(scope,allowed);
        if rebuilt==0,trial.reason='不适用：没有可安全重建的同侧高扇出网络';return;end
    elseif mode=="fan-trees"
        c.polishSeed=seed;
        [rebuilt,applyNote]=simunanju.layout.rebuildFanoutTrees(scope, ...
            'IsCancelled',opt.IsCancelled);
        if rebuilt==0,trial.reason=applyNote;return;end
    elseif ismember(mode,["local-repair","fit-and-repair","paths-and-repair","best-local","refine-overlaps"])
        start=seed;
        if start.numBlockOverlaps==0 && ismember(mode,["local-repair","best-local"])
            trial.reason='不需要局部修整：没有块重叠'; return
        end
        if ismember(mode,["fit-and-repair","paths-and-repair"])
            changed=0;
            if opt.OptimizeBlockHeights,changed=simunanju.layout.fitCollector(scope);end
            if mode=="paths-and-repair", changed=changed+simunanju.layout.straightenDetours(scope); end
            if changed==0, trial.reason='不适用：无匹配的汇聚端口或冗余绕线'; return; end
            if ~isequaln(simunanju.layout.diagramSignature(scope),semantic),trial.reason='拒绝：粗调后端口或信号属性不一致';return;end
            start=simunanju.metrics.layoutMetrics(scope); save_system(probe,file,'SaveDirtyReferencedModels','off');
        end
        maxMove=inf;
        if mode=="refine-overlaps"
            simunanju.layout.straightenDetours(scope);
            if ~isequaln(simunanju.layout.diagramSignature(scope),semantic),trial.reason='拒绝：信号属性变化';return;end
            start=simunanju.metrics.layoutMetrics(scope); maxMove=50;
            save_system(probe,file,'SaveDirtyReferencedModels','off');
        end
        clear cleanup
        simunanju.layout.repairInCopy(file,suffix,start,semantic,opt.IsCancelled,maxMove);
        if cancelled(opt),trial.reason='已取消';return;end
        probe=load_system(file); cleanup=onCleanup(@() closeOwned(probe));
    elseif ismember(mode,["channel-lanes","channel-keep-fit","channel-routed","channel-fit","channel-branches"])
        keep=ismember(mode,["channel-lanes","channel-keep-fit"]);
        done=simunanju.layout.channelLanes(scope,struct('PreserveRouting',keep));
        if ~done, trial.reason='不适用：未识别出有独立输入通道的汇聚及反馈结构';return;end
        if ismember(mode,["channel-keep-fit","channel-fit","channel-branches"])
            if opt.OptimizeBlockHeights, simunanju.layout.fitCollector(scope); end
            simunanju.layout.straightenDetours(scope);
        end
        if mode=="channel-branches"
            stage=simunanju.metrics.layoutMetrics(scope);
            % Spend at most half of the bends already saved to improve remaining
            % diagonal branches. The whole candidate still faces the original gate.
            allowance=max(0,floor((baseline.numBends-stage.numBends)/2));
            simunanju.layout.routeTerminalSegments(scope,allowance,opt.IsCancelled);
        end
    else
        applyNote=applyCandidate(scope,mode,opt,c.policy.restricted);
    end
    if c.wantsStyle, simunanju.layout.applyLayoutStyle(scope,c.names,c.style); end
catch ME
    % Keep the innermost frame: "candidate failed" alone made a one-line bug
    % take a debug session to locate.
    where='';
    for k = 1:min(3,numel(ME.stack))
        where=[where sprintf(' [%s:%d]',ME.stack(k).name,ME.stack(k).line)]; %#ok<AGROW>
    end
    trial.reason=sprintf('候选执行失败：%s%s',ME.message,where); trial.errorId=ME.identifier; return
end
[trial.accepted,trial.reason,trial.metrics]=judge(scope,mode,opt,c,baseline);
if ~isempty(applyNote), trial.reason=[applyNote '；' trial.reason]; end
if ~trial.accepted, return; end
% Only a candidate that can become the new best is worth saving and reloading;
% a gate-passing but dominated candidate stays an in-memory measurement.
if ~isempty(bestKey)
    key=simunanju.metrics.rankingKey(baseline,trial.metrics);
    if ~better(key,bestKey), return; end
end
save_system(probe,file,'SaveDirtyReferencedModels','off'); clear cleanup
probe=load_system(file); sanitizeCallbacks(probe); cleanup=onCleanup(@() closeOwned(probe));
[trial.accepted,trial.reason,trial.metrics]=judge(scope,mode,opt,c,baseline);
if ~isempty(applyNote), trial.reason=[char(applyNote) '；' trial.reason]; end
end

function [ok,why,q]=judge(scope,mode,opt,c,baseline)
ok=false; q=[];
protectTree=ismember(mode,["fan-two-sided","quiet-channels","joint-terminals","pin-repair","compact-outer"]);
if protectTree
    [sem,geo,branches]=simunanju.layout.diagramSignature(scope);
    if ~isequal(branches,c.seedBranches) || ~isequal(geo.orientations,c.seedGeometry.orientations)
        why='拒绝：走线改变了分支归属或块方向'; return
    end
else
    [sem,geo]=simunanju.layout.diagramSignature(scope);
end
if ~isequaln(sem,c.semantic), why='拒绝：连接、信号元数据或块行为参数发生变化'; return; end
if c.policy.restricted && ~isequaln(simunanju.layout.selectionGuard(scope,c.names),c.fixed)
    why='拒绝：选区外的块、注释或固定信号段发生变化'; return
end
% Compare local changes with the seed actually being polished, including
% any earlier placement in this sweep, not just the original input.
if protectTree || mode=="fan-trunks", before=c.seedGeometry; else, before=c.geometry; end
[placed,why]=simunanju.layout.validatePlacement(mode,before,geo,sem,c.policy,opt);
if ~placed,why=['拒绝：' why]; return;end
if ~isequaln(simunanju.layout.styleSnapshot(scope),c.expectedStyle)
    why='拒绝：显示样式与源图上预先计算的目标不符';return
end
q=simunanju.metrics.layoutMetrics(scope);
try
    scene=simunanju.layout.sceneModel(scope);
    [sceneOk,sceneWhy]=simunanju.layout.validateSceneModel(scene);
catch ME
    sceneOk=false; sceneWhy=ME.message;
end
if ~sceneOk
    why=['拒绝：场景快照无效：' sceneWhy]; return
end
[ok,why]=simunanju.metrics.qualityGate(baseline,q,mode);
if ok && protectTree && c.fromWinner
    % When a previous winner seeded the polish, protect that layout too.
    [ok,why]=simunanju.metrics.qualityGate(c.polishSeed,q,mode);
end
if ok && mode=="terminal-polish"
    % A polish competes with the ALREADY ACCEPTED seed, not merely with the
    % scatter. Never trade a crossing, bend, or more whitespace for a shorter spur.
    strict={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends'};
    if any(cellfun(@(f)q.(f)>c.polishSeed.(f),strict)) || ...
            q.totalLineLength>c.polishSeed.totalLineLength+1e-8 || q.layoutArea>c.polishSeed.layoutArea
        ok=false; why='局部拉直使已选布局退步；保留已选结果';
    else
        [ok,why]=simunanju.metrics.qualityGate(c.polishSeed,q);
    end
end
if ~ok && mode=="style-only" && c.wantsStyle && isequaln(geo,c.geometry) && strcmp(why,'no measurable improvement')
    ok=true; why='仅应用所请求的外观；几何、连接与参数未变';
end
if ok && mode=="fan-trees"
    seed=c.polishSeed;
    strict={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments', ...
        'numCrossings','numBends','numTripleBranchings'};
    if any(cellfun(@(f)q.(f)>seed.(f),strict)) || ...
            q.totalTooSmallLineLineDistance>seed.totalTooSmallLineLineDistance+1e-9 || ...
            q.totalLineLength>seed.totalLineLength+1e-8
        ok=false; why='扇出树重建使已选布局的交叉、折弯或线长退步';
    else
        [ok,why]=simunanju.metrics.qualityGate(seed,q);
    end
end
if ok && mode=="compact-outer"
    seed=c.polishSeed;
    strict={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments', ...
        'numCrossings','numBends','numTripleBranchings'};
    if any(cellfun(@(f)q.(f)>seed.(f),strict)) || ...
            q.totalTooSmallLineLineDistance>seed.totalTooSmallLineLineDistance+1e-9 || ...
            q.totalLineLength>seed.totalLineLength+1e-8 || ...
            q.layoutArea>seed.layoutArea+1e-8
        ok=false; why='外侧走线内收使已选布局退步；保留已选结果';
    else
        [ok,why]=simunanju.metrics.qualityGate(seed,q,mode);
    end
end
end

function tf=better(key,best)
if isempty(best),tf=true; return; end
ix=find(key~=best,1); tf=~isempty(ix)&&key(ix)<best(ix);
end

function notify(opts,step,total,label)
if ~isempty(opts.OnProgress),opts.OnProgress(step,total,char(label));end
end

function tf=cancelled(opts)
tf=~isempty(opts.IsCancelled) && opts.IsCancelled();
end

function tf=hasOppositeTwoCycle(g)
tf=false;
if isempty(g.edges) || size(g.edges,1)<2, return; end
orient=strings(numel(g.blocks),1);
for k=1:numel(g.blocks), orient(k)=string(get_param(g.blocks{k},'Orientation')); end
e=g.edges(:,1:2);
for k=1:size(e,1)
    u=e(k,1); v=e(k,2);
    if u==v || ~any(e(:,1)==v & e(:,2)==u), continue; end
    if any(orient([u v])=="left") && any(orient([u v])=="right")
        tf=true; return
    end
end
end

function note = applyCandidate(scope,mode,opt,restricted)
% Runs only against a disposable fresh file; do not use on a caller's model.
% note describes a graphical normalisation the candidate applied, so the user
% is told why block icons changed; empty when nothing was mirrored.
note='';
if mode=="mirror-feedback"
    [flipped,restore]=simunanju.layout.mirrorFeedbackSources(scope); %#ok<ASGLU>
    if flipped==0
        note='当前图层没有可镜像的反馈源块。';
        return
    end
end
if mode=="classic-chain"
    note=classicChain(scope,opt,restricted);
    return
end
if mode=="align-ports"
    % Keep the arrangement the user already has; only remove the small jogs that
    % come from a port pitch that does not match the peer rows (a 3-port state
    % machine 30 px shorter than its destination jogs every one of its wires).
    % Only the nets attached to a resized block are re-routed, so the rest of the
    % diagram keeps its geometry.
    if ~opt.OptimizeBlockHeights, return; end
    repair = simunanju.layout.fitPortPitch(scope);
    if repair.resized == 0, return; end
    rects = zeros(numel(repair.blocks),4);
    for k = 1:numel(repair.blocks), rects(k,:) = double(get_param(repair.blocks{k},'Position')); end
    % Growing a block can swallow a foreign wire (the row above the chart). That
    % wire is re-routed too - only its own geometry changes, and the defect check
    % below puts it back if the router cannot find a clean path.
    roots = unique([incidentRoots(scope,repair.blocks); crossingRoots(scope,rects)]);
    % Simulink's router does not know our block rectangles: a straight run can
    % clip an intervening block. Keep the old geometry for exactly those nets
    % (they keep their jog; the rest become straight).
    snaps = cell(numel(roots),1);
    for k = 1:numel(roots), snaps{k} = netSnapshot(roots(k)); end
    for k = 1:numel(roots)
        try
            Simulink.BlockDiagram.routeLine(roots(k));
        catch
        end
    end
    BP = blockMatrix(scope);
    for k = 1:numel(roots)
        if simunanju.layout.treeDefects(roots(k), BP) > 0
            restoreNet(snaps{k});
        end
    end
    note = sprintf('已按端口间距调整 %d 个块高，只重走相关网络', repair.resized);
    return
end
if mode=="refine-routing"
    simunanju.layout.straightenDetours(scope); return
end
if mode=="direct-paths"
    if opt.OptimizeBlockHeights, simunanju.layout.fitCollector(scope); end
    simunanju.layout.straightenDetours(scope); return
elseif mode=="collector-fit"
    if opt.OptimizeBlockHeights, simunanju.layout.fitCollector(scope); end
    return
end
if mode == "separate-x" || mode == "separate-y"
    simunanju.layout.separateOverlaps(scope,1+(mode=="separate-y")); return
end
if mode == "lane-refine" || mode == "deconflict"
    simunanju.layout.refineLanes(scope,mode=="deconflict"); return
end
g = []; routeInfo = [];
if ~ismember(mode,["route-only","align-ports"])
    % A block drawn with Orientation='left' has its inputs on the right; two
    % right-facing ports cannot be joined without a loop at any x ordering, so
    % mirror it before the column layout. Graphical only: port numbers,
    % parameters and connectivity are untouched.
    if ismember(mode,["port-layers","port-layers-balanced","port-layers-balanced-split","port-layers-balanced-joint","port-layers-pitch","anchored-columns","components","sift","sift-ports","virtual-flow","column-grid","branch-delayed","feedback-fold"])
        [flipped,unflip]=simunanju.layout.normalizeOrientation(scope); %#ok<ASGLU>
        if flipped>0
            note=sprintf('已镜像 %d 个反向块（仅图形方向，端口与连接不变）',flipped);
        end
    end
    if mode=="feedback-fold"
        [mirrored,restoreMirror]=simunanju.layout.mirrorFeedbackSources(scope); %#ok<ASGLU>
        if mirrored==0
            note='当前图没有可折叠的小反馈状态环。';
            return
        end
        note=sprintf('%s；折叠 %d 个反馈状态块',note,mirrored);
    end
    % Two placement rounds at most: the first may discover that some blocks
    % need a coarser port pitch, and a height change invalidates the geometry
    % the solver produced, so the solve is repeated once with the new sizes.
    % Areas frame groups the user made. Moving blocks without them leaves the
    % frame behind as a big empty rectangle, which is what a laid-out copy looks
    % like when the annotation stays put. Membership is recorded on the input
    % state, before any coordinate is written.
    areaState = simunanju.layout.followAnnotations(scope,[],~restricted);
    for attempt = 1:2
        gCore = simunanju.layout.buildGraph(scope);
        if isempty(gCore.blocks), break; end
        if ~isempty(gCore.portBlocks) && ...
                ~ismember(mode,["route-only","align-ports","virtual-flow"])
            g = simunanju.layout.withPortBlocks(gCore);
        else
            g = gCore;
        end
        n = numel(g.blocks);
        if ismember(mode,["branch-delayed","feedback-fold","cycle-aware"]) && n>12
            note='小图专用候选超过 12 个节点预算，跳过以避免组合求解拖慢大模型。';
            return
        end
        if mode=="cycle-aware" && ~hasOppositeTwoCycle(g)
            note='当前图没有异向二元控制环。';
            return
        end
        pos = cell2mat(cellfun(@(p) get_param(p,'Position'),g.blocks(:),'UniformOutput',false));
        roots = g.rootNodes; % all immediate consumers of the diagram's input ports
        org = min(pos(:,1:2),[],1);
        % The reference packs rows far tighter than Simulink's default spacing, so
        % 'tight-rows' solves and places port rows with a reduced pitch. Only the
        % vertical pitch changes: column gaps and block sizes stay as they are.
        vg = opt.VGap; if mode=="tight-rows", vg = max(16, round(opt.VGap*0.7)); end
        % Long names overflow their block; widen the column gap in the SOLVE so
        % the channel routes are built for the final coordinates (shifting
        % columns afterwards invalidates them).
        baseGap = opt.HGap;
        if ismember(mode,["branch-delayed","feedback-fold","cycle-aware"]) && n<=12
            % Small delayed-branch diagrams pack better on a 45 px channel
            % pitch. Caption overflow still raises the gap through the normal
            % label allowance below, so text clearance is never traded away.
            baseGap = min(baseGap,45);
        end
        hg = max(baseGap,simunanju.layout.labelAllowance(g));
        if mode == "components"
            % Independent function groups are solved and routed separately, then
            % stacked: a global solve interleaves the groups and turns their
            % separate wires into crossings.
            solverOpt = struct('HGap',hg,'VGap',opt.VGap, ...
                'OrderIterations',opt.OrderIterations,'PortRows',true, ...
                'BalanceLayers',false,'RootNodes',unique(roots,'stable'));
            [xy, linfo] = simunanju.layout.componentSolver(g, solverOpt);
        elseif mode=="virtual-flow"
            [anchorsIn,anchorsOut]=boundaryAnchors(g);
            [xy,linfo]=simunanju.layout.placeVirtualFlow(g,opt.links,opt.linkNames, ...
                hg,vg,opt.OrderIterations,anchorsIn,anchorsOut);
            note=sprintf('辅助排序：%d 对本层标签，%d 条具名总线关系；不创建物理线。', ...
                size(opt.links.tags,1),size(opt.links.bus,1));
        else
            anchorsIn=zeros(0,2); anchorsOut=zeros(0,2);
            if mode=="sift-ports", [anchorsIn,anchorsOut]=boundaryAnchors(g); end
            if mode=="anchored-columns", initialY=pos(:,2); else, initialY=[]; end
            lastNodes=zeros(0,1);
            if isfield(g,'layoutIncludesPorts') && g.layoutIncludesPorts && ...
                    isfield(g,'portInfo') && ~isempty(g.portInfo)
                nPort=numel(g.portBlocks); nCore=n-nPort;
                portKind=string(cellfun(@(a)a.kind,g.portInfo,'UniformOutput',false));
                lastNodes=nCore+reshape(find(portKind=="Outport"),[],1);
            end
            nodeGapOpt=opt.NodeGap;
            if ismember(mode,["branch-delayed","feedback-fold","cycle-aware"]) && nodeGapOpt<0
                % The delayed-branch solver aligns banks on the physical 5 px
                % grid. Five pixels is the measured minimum that keeps those
                % rows distinct without adding avoidable vertical whitespace.
                nodeGapOpt=5;
            end
            layoutEdges=g.edges; layoutNIn=g.nIn; layoutInOffset=g.inOffset;
            layoutInPoint=g.inPoint; layoutInSide=g.inSide;
            if isfield(g,'layoutEdges')
                layoutEdges=g.layoutEdges; layoutNIn=g.layoutNIn;
                layoutInOffset=g.layoutInOffset;
                layoutInPoint=g.layoutInPoint; layoutInSide=g.layoutInSide;
            end
            if ismember(mode,["port-layers-balanced","port-layers-balanced-split"])
                packStyle="area";
            else
                packStyle="perimeter";
            end
            [xy, linfo] = simunanju.layout.layeredLayout(n,g.sz,layoutEdges,'HGap',hg,'VGap',vg, ...
                'NIn',layoutNIn,'NOut',g.nOut,'InOffset',layoutInOffset,'OutOffset',g.outOffset, ...
                'InPoint',layoutInPoint,'OutPoint',g.outPoint, ...
                'InSide',layoutInSide,'OutSide',g.outSide, ...
                'RootNodes',unique(roots,'stable'),'OrderIterations',opt.OrderIterations, ...
                'BalanceLayers',ismember(mode,["port-layers-balanced","port-layers-balanced-split","port-layers-balanced-joint","column-grid","mirror-feedback","preserve-orientation"]), ...
                'Sift',mode=="sift",'SiftPins',mode=="sift-ports", ...
                'InputAnchors',anchorsIn,'OutputAnchors',anchorsOut, ...
                'PortRows',ismember(mode,["port-layers","port-layers-balanced","port-layers-balanced-split","port-layers-balanced-joint","port-layers-pitch","sift","sift-ports","column-grid","mirror-feedback","preserve-orientation","branch-delayed","feedback-fold","cycle-aware"]), ...
                'DelayBranches',mode=="branch-delayed", ...
                'JointOrder',ismember(mode,["port-layers-balanced-joint","branch-delayed","cycle-aware"]), ...
                'FoldFeedback',ismember(mode,["feedback-fold","cycle-aware"]), ...
                'Stagger',mode~="column-grid", ...
                'LastNodes',lastNodes, ...
                'InitialY',initialY, ...
                'NodeGap',nodeGapOpt, ...
                'FanoutBalance',mode=="port-layers-balanced-split", ...
                'IsolatedPack',packStyle, ...
                'PreserveOrder',mode=="anchored-columns");
            if mode=="cycle-aware"
                [xy,sideMoves]=simunanju.layout.positionSideFacingLeaves(xy,g,30);
                if sideMoves>0
                    % Placement moved after route synthesis; let Simulink
                    % regenerate every data line from the final ports.
                    linfo.routes=cell(size(g.edges,1),1);
                    linfo.sideFacingMoves=sideMoves;
                end
            end
        end
        if linfo.deferredLongEdges>0
            note=sprintf('%s 长边占位 %d/%d，%d 条长边及其同源网络交由原生路由。', ...
                note,linfo.dummies,linfo.requestedDummies,linfo.deferredLongEdges);
        end
        if isfield(linfo,'orderSearch')
            os=linfo.orderSearch;
            diagnostic=sprintf('层序逆序减少 %d（整层求解 %d、重插 %d、预算跳过 %d）；非画布交叉数', ...
                os.crossingsSaved,os.exactSolves,os.siftPasses,os.budgetSkips);
            if isempty(note), note=diagnostic; else, note=[note '；' diagnostic]; end
        end
        if isfield(linfo,'gridOffsets')
            gi0 = find(isfinite(linfo.gridOffsets),1);
            if ~isempty(gi0)
                residual = mod(round(xy(gi0,2)) + org(2) + linfo.gridOffsets(gi0),5);
                if residual ~= 0
                    adjust = -residual;
                    if org(2) + adjust < 0, adjust = adjust + 5; end
                    org(2) = org(2) + adjust;
                end
            end
        end
        xy = round(xy) + org;
        for k=1:n
            proposed=[xy(k,:) xy(k,:)+g.sz(k,:)];
            if ~isequal(pos(k,:),proposed), set_param(g.blocks{k},'Position',proposed); end
        end
        simunanju.layout.followAnnotations(scope,areaState);
        if ~isfield(g,'layoutIncludesPorts') || ~g.layoutIncludesPorts
            if mode=="tight-rows", portOpt=opt; portOpt.VGap=vg; else, portOpt=opt; end
            positionPorts(g,xy,portOpt);
        end
        if mode == "components"
            % Packing groups and then aligning port blocks can leave a residual
            % overlap between two groups; the hard gate forbids any overlap.
            simunanju.layout.separateOverlaps(scope,1);
        end
        % From/Goto are feed points, not sources: put each stub next to the block
        % it serves instead of stacking all of them in layer 0. Their nets get new
        % geometry, so the channels computed for the old positions are unusable.
        if simunanju.layout.alignVirtualStubs(scope) > 0
            linfo = [];
        end
        routeInfo = [];
        if ~isempty(linfo) && isfield(linfo,'routes')
            rt = linfo.routes;
            for k=1:numel(rt)
                if ~isempty(rt{k}), rt{k} = round(rt{k} + org); end
            end
            linfo.routes = rt; routeInfo = linfo;
        end
        % Port pitch: a 5-port Sum 30px tall spaces its inputs 5px apart, so no
        % wire can land on its row. Growing the block coarsens the pitch.
        if attempt == 1 && mode == "branch-delayed"
            fitHeight = simunanju.layout.fitPortHeights(scope,[],true);
            if fitHeight == 0, break; end
            if isempty(note)
                note = sprintf('已按端口间距调整 %d 个块高', fitHeight);
            else
                note = sprintf('%s；已按端口间距调整 %d 个块高', note, fitHeight);
            end
        elseif attempt == 1 && mode == "port-layers-pitch"
            pitch = simunanju.layout.fitPortPitch(scope);
            if pitch.resized == 0, break; end
            if isempty(note)
                note = sprintf('已按端口间距调整 %d 个块高', pitch.resized);
            else
                note = sprintf('%s；已按端口间距调整 %d 个块高', note, pitch.resized);
            end
        else
            break
        end
    end
    end
% Route the existing root lines AND their branch children. Routing only the
% roots leaves children on the pre-move geometry, which reads as lines through
% blocks. No delete_line/add_line and no stale branch handles.
if ismember(mode,["port-layers-balanced","port-layers-balanced-split"])
    nFlat=simunanju.layout.flattenFanoutLines(scope);
    if nFlat>0, note=sprintf('%s；重分组 %d 棵扇出线树',note,nFlat); end
end
% Trees the channel router is about to rewrite completely are skipped: routing
% is the dominant per-candidate cost. A tree whose route fails its own check is
% then routed here, so no tree keeps pre-move geometry.
covered = zeros(0,1);
if ~isempty(routeInfo)
    covered = simunanju.layout.coveredRoots(scope,g,routeInfo);
end
simunanju.layout.rerouteAll(scope, covered);
% The auto-router still crosses lines that the ordering kept apart; write the
% solver's channel polylines over the forward nets when they are available.
if ~isempty(routeInfo)
    rep = simunanju.layout.applyRoutes(scope,g,routeInfo);
    if ~isempty(rep.rollbackRoots)
        simunanju.layout.rerouteAll(scope, setdiff(covered,rep.rollbackRoots));
    end
end
% Feedback nets drawn through the middle of the diagram cross every forward
% run; give them a lane below the blocks. Only Points change, and a lane that
% would hit a block is reverted inside the pass.
if mode ~= "refine-routing" && mode ~= "lane-refine" && mode ~= "deconflict"
    simunanju.layout.routeFeedbackLanes(scope);
end
if mode=="feedback-fold"
    simunanju.layout.straightenDetours(scope);
end
end

function [inputs,outputs]=boundaryAnchors(g)
% Retain every direct interface peer, not just the first destination on a fan.
inputs=zeros(0,2); outputs=zeros(0,2);
for k=1:numel(g.portInfo)
    a=g.portInfo{k}; [hit,id]=ismember(a.peers,g.blocks); id=id(hit);
    if isempty(id) || ~isfinite(a.port), continue; end
    rows=[id(:),repmat(a.port,numel(id),1)];
    if strcmp(a.kind,'Inport'), inputs=[inputs;rows]; else, outputs=[outputs;rows]; end %#ok<AGROW>
end
end

function positionPorts(g,xy,opt)
nb=numel(g.portBlocks); if nb==0, return; end
old = cell2mat(cellfun(@(p) get_param(p,'Position'),g.portBlocks(:),'UniformOutput',false));
sizeP=old(:,3:4)-old(:,1:2); targetY=old(:,2); isInput=false(nb,1); portNo=zeros(nb,1);
for i=1:nb
    a=g.portInfo{i}; portNo(i)=a.port; isInput(i)=strcmp(a.kind,'Inport');
    if isempty(a.peer) || ~isfinite(a.peerPort) || a.peerPort<1, continue; end
    ph=get_param(a.peer,'PortHandles');
    if isInput(i), ph=ph.Inport; else, ph=ph.Outport; end
    if a.peerPort<=numel(ph)
        pp=get_param(ph(a.peerPort),'Position'); targetY(i)=pp(2)-sizeP(i,2)/2;
    end
end
for side=[true false]
    ids=find(isInput==side); [~,ord]=sort(portNo(ids)); ids=ids(ord);
    if isempty(ids), continue; end
    gap=[0;cumsum(sizeP(ids(1:end-1),2)+max(8,opt.VGap/2))];
    tops=round(cummax(targetY(ids)-gap)+gap);
    for j=1:numel(ids)
        k=ids(j);
        if side, x=min(xy(:,1))-opt.PortMargin-sizeP(k,1); else, x=max(xy(:,1)+g.sz(:,1))+opt.PortMargin; end
        tl=[round(x) tops(j)]; proposed=[tl tl+sizeP(k,:)];
        if ~isequal(old(k,:),proposed), set_param(g.portBlocks{k},'Position',proposed); end
    end
end
end

function closeOwned(h)
if ishandle(h), close_system(h,0); end
end

function sanitizeCallbacks(h)
% Publishing a copy must not replay project save/close hooks.
try
    set_param(h,'PreSaveFcn','','PostSaveFcn','','CloseFcn','');
catch
end
end

function cleanScratch(trial,folder)
% Only remove named files inside this invocation's private directory. The
% directory may also hold a copied data dictionary and scratch previews.
files = {trial,fullfile(folder,'winner.slx')};
for k=1:numel(files), if isfile(files{k}), delete(files{k}); end, end
if isfolder(folder), [ok,msg]=rmdir(folder,'s'); if ~ok, warning('simunanju:preview:Cleanup','%s',msg); end, end
end

function roots = incidentRoots(~, paths)
% Root line of every net attached to the given blocks.
roots = zeros(0,1);
for k = 1:numel(paths)
    try
        ph = get_param(paths{k},'PortHandles');
    catch
        continue
    end
    hs = [ph.Inport(:); ph.Outport(:)];
    for q = 1:numel(hs)
        if hs(q) <= 0, continue; end
        l = get_param(hs(q),'Line');
        if l <= 0, continue; end
        r = l;
        while get_param(r,'LineParent') ~= -1, r = get_param(r,'LineParent'); end
        roots(end+1,1) = r; %#ok<AGROW>
    end
end
roots = unique(roots);
end

function snap = netSnapshot(root)
snap = struct('h',{},'pts',{});
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    snap(end+1) = struct('h',h,'pts',double(get_param(h,'Points'))); %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function restoreNet(snap)
for k = 1:numel(snap)
    if snap(k).h > 0 && ishandle(snap(k).h)
        try, set_param(snap(k).h,'Points',snap(k).pts); catch, end
    end
end
end

function BP = blockMatrix(scope)
bs = find_system(scope,'SearchDepth',1,'Type','block','Parent',scope);
if isempty(bs), BP = zeros(0,4); return; end
P = get_param(bs,'Position');
if iscell(P), BP = cell2mat(P); else, BP = reshape(double(P),numel(bs),4); end
end

function roots = crossingRoots(scope, rects)
% Root nets with a segment inside any of the given rectangles.
roots = zeros(0,1);
ls = find_system(scope,'FindAll','on','Type','line');
for k = 1:numel(ls)
    P = get_param(ls(k),'Points');
    if size(P,1) < 2, continue; end
    hit = false;
    for q = 1:size(P,1)-1
        sx = [min(P(q,1),P(q+1,1)) max(P(q,1),P(q+1,1))];
        sy = [min(P(q,2),P(q+1,2)) max(P(q,2),P(q+1,2))];
        for r = 1:size(rects,1)
            if sx(1) < rects(r,3) && rects(r,1) < sx(2) && sy(1) < rects(r,4) && rects(r,2) < sy(2)
                hit = true; break
            end
        end
        if hit, break; end
    end
    if hit
        rt = ls(k);
        while get_param(rt,'LineParent') ~= -1, rt = get_param(rt,'LineParent'); end
        roots(end+1,1) = rt; %#ok<AGROW>
    end
end
roots = unique(roots);
end

function note = classicChain(scope,opt,restricted)
% A bounded second placement trajectory. It reproduces the conservative
% column-order and routing sequence that remains valuable on small diagrams
% where the modern joint row solver lands in a slightly different local basin.
note='';
g=simunanju.layout.buildGraph(scope);
n=numel(g.blocks);
if n==0 || n>40
    note='经典候选仅用于不超过 40 个核心块的图层'; return
end
pos=cell2mat(cellfun(@(p)get_param(p,'Position'),g.blocks(:),'UniformOutput',false));
roots=g.rootNodes;
org=min(pos(:,1:2),[],1);
hg=max(opt.HGap,simunanju.layout.labelAllowance(g));
vg=opt.VGap;
areaState=simunanju.layout.followAnnotations(scope,[],~restricted);
[xy,linfo]=simunanju.layout.layeredLayoutClassic(n,g.sz,g.edges, ...
    'HGap',hg,'VGap',vg,'NIn',g.nIn,'NOut',g.nOut, ...
    'InOffset',g.inOffset,'OutOffset',g.outOffset, ...
    'RootNodes',unique(roots,'stable'),'OrderIterations',opt.OrderIterations, ...
    'BalanceLayers',false,'PortRows',false);
xy=round(xy)+org;
% Preserve the incoming row order inside each rank, as the conservative
% anchored-column candidate does.
for x=unique(xy(:,1)).'
    ids=find(xy(:,1)==x);
    [~,ix]=sortrows([pos(ids,2),ids]);
    ids=ids(ix);
    y=-inf;
    for j=1:numel(ids)
        b=ids(j);
        xy(b,2)=max(pos(b,2),y);
        y=xy(b,2)+g.sz(b,2)+opt.VGap;
    end
end
for k=1:n
    set_param(g.blocks{k},'Position',[xy(k,:) xy(k,:)+g.sz(k,:)]);
end
simunanju.layout.followAnnotations(scope,areaState);
positionPorts(g,xy,opt);
if simunanju.layout.alignVirtualStubs(scope)>0
    linfo=[];
end %#ok<NASGU>
simunanju.layout.rerouteAll(scope,[]);
simunanju.layout.routeFeedbackLanes(scope);
simunanju.layout.routeFanTrunks(scope,strings(0,1));
simunanju.layout.refineLanes(scope,false);
simunanju.layout.tidyTerminals(scope);
note='经典分层 → 扇出干线 → 列间精修';
end
