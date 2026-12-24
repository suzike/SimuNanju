function r=previewLayout(system,opts)
%PREVIEWLAYOUT Publish a verified, stable layout of a SAVED model, never edit it.
% r=simunanju.previewLayout(scope,'Mode','auto'|'refine'|'complete','Selection',names).
% 'complete' runs Auto, eligible joint terminals, and Refine on private copies.
% It verifies each stage separately and returns a single writeback report.
% If the editor changes a Complete preview when opening it, the verified
% canvas is shown as a static render instead (r.previewDisplay='image').
% For dirty/unsaved diagrams use previewCurrentDiagram. ForceReevaluate=true
% bypasses the session receipt. Stability means a full uncached sweep of the
% same portfolio found no admissible change, not that the global optimum is known.
arguments
    system
    opts.OutputDir (1,1) string = string(fullfile(tempdir,'SimuNanjuPreviews'))
    opts.OpenPreview (1,1) logical = true
    opts.Mode (1,1) string = ""
    opts.Selection = strings(0,1)
    opts.IncludeBlocksWithoutPorts (1,1) logical = true
    opts.OptimizeBlockHeights = []
    opts.OptimizeRefineHeights = []  % complete only; inherits OptimizeBlockHeights
    opts.RefineMaxShift (1,1) double {mustBeInteger,mustBeNonnegative,mustBeLessThanOrEqual(opts.RefineMaxShift,30)} = 12
    opts.Style (1,1) struct = struct()
    opts.ApplyStyle (1,1) logical = true
    opts.Strategies (1,:) string = strings(1,0)
    opts.HGap (1,1) double {mustBeFinite,mustBePositive} = 70
    opts.VGap (1,1) double {mustBeFinite,mustBePositive} = 40
    opts.PortMargin (1,1) double {mustBeFinite,mustBePositive} = 80
    opts.OrderIterations (1,1) double {mustBeInteger,mustBeNonnegative} = 8
    opts.OnProgress = []
    opts.IsCancelled = []
    opts.ForceReevaluate (1,1) logical = false
    opts.MaxSweeps (1,1) double {mustBeInteger,mustBeGreaterThanOrEqual(opts.MaxSweeps,2),mustBeLessThanOrEqual(opts.MaxSweeps,16)} = 8
end
scope=getfullname(get_param(system,'Handle')); root=bdroot(scope); suffix=scope(numel(root)+1:end);
file=get_param(root,'FileName');
if ~strcmp(get_param(root,'SimulationStatus'),'stopped'),error('simunanju:preview:Running','请先停止仿真。');end
if ~isfile(file)||strcmp(get_param(root,'Dirty'),'on'),error('simunanju:preview:Unsaved','请用 previewCurrentDiagram 预览内存图纸；不会替你保存当前编辑。');end
for cb={opts.OnProgress,opts.IsCancelled}
    assert(isempty(cb{1})||isa(cb{1},'function_handle'),'simunanju:preview:Callback','Expected a function handle or [].');
end
if opts.Mode=="complete"
    r=completeLayoutPreview(scope,opts);
    return
end
assert(isempty(opts.OptimizeRefineHeights),'simunanju:preview:Heights', ...
    'OptimizeRefineHeights 仅用于综合布局；单阶段请使用 OptimizeBlockHeights。');
opts=rmfield(opts,'OptimizeRefineHeights');
policy=simunanju.layout.previewPolicy(scope,opts);
% Never pass handles from the original diagram into a different loaded model.
if ~isempty(opts.Selection),opts.Selection=policy.requested;end
checksum=Simulink.getFileChecksum(file); [sem0,geo0]=simunanju.layout.diagramSignature(scope);
names=strings(0,1);if policy.restricted,names=policy.names;end
style=struct();if opts.ApplyStyle && ~isempty(policy.names),style=opts.Style;end
[style0,goalStyle]=simunanju.layout.styleSnapshot(scope,names,style);
if policy.restricted && ~isempty(names),outside=simunanju.layout.selectionGuard(scope,names);else,outside=[];end
key=struct('mode',policy.mode,'scope',sort(policy.requested),'partial',policy.restricted,'eligible',sort(policy.names), ...
    'strategies',policy.modes,'includePortless',opts.IncludeBlocksWithoutPorts,'heights',policy.optimizeHeight, ...
    'shift',opts.RefineMaxShift,'gap',[opts.HGap opts.VGap opts.PortMargin],'order',opts.OrderIterations, ...
    'style',style,'label','verified-portfolio-v4');
if ~opts.ForceReevaluate && ~isempty(policy.names) && ...
        simunanju.layout.repeatReceipt('check',file,suffix,key,sem0,geo0,style0,checksum)
    metrics=simunanju.metrics.layoutMetrics(scope);
    r=basicReport(file,scope,policy,metrics); r.alreadyProcessed=true;
    r.reason='该文件、图层、几何、样式及设置与本会话已通过强制重算的结果完全相同。';
    r.stability=struct('verified',true,'source','verified-session-receipt','sweeps',0,'history',[]);
    if ~isempty(opts.IsCancelled) && opts.IsCancelled(),r.cancelled=true;r.alreadyProcessed=false;end
    return
end
% All successful intermediate files stay here. Nothing is copied to the user's
% output directory until the extra full sweep finishes, including on cancellation.
work=tempname; [ok,msg,id]=mkdir(work);assert(ok&&isempty(id),'simunanju:preview:Output','%s',msg);
clean=onCleanup(@() rmdir(work,'s'));
args=rmfield(opts,{'ForceReevaluate','MaxSweeps'}); args.OpenPreview=false;args.OutputDir=work;
last=''; strategy=''; startStyleChanged=false; hist=struct('strategy',{},'changed',{},'errors',{},'summary',{}); verified=false;
routingOnly=true;
for round=1:opts.MaxSweeps
    if round==1
        at=scope;
    else
        if ~isempty(opts.IsCancelled)&&opts.IsCancelled(), r.cancelled=true;break;end
        [~,n]=fileparts(last); guard=ownLoad(last); at=[n suffix]; %#ok<NASGU> % guard keeps copy loaded
        if ~isempty(opts.OnProgress)
            f=opts.OnProgress; args.OnProgress=@(k,total,label) f(k,total,sprintf('稳定性复核 %d：%s',round-1,label));
        end
    end
    nv=namedargs2cell(args); pass=simunanju.layout.previewPass(at,nv{:});
    errors={pass.trials.errorId}; bad=find(~cellfun(@isempty,errors));
    if round==1
        r=pass; r.alreadyProcessed=false;
    elseif pass.accepted || pass.cancelled || ~isempty(bad)
        clear guard
    end
    hist(end+1)=struct('strategy',pass.strategy,'changed',pass.accepted,'errors',{errors(bad)},'summary',pass.reason); %#ok<AGROW>
    if pass.cancelled, r.cancelled=true;break;end
    if ~isempty(bad)
        error('simunanju:preview:CandidateError','%s: %s',pass.trials(bad(1)).strategy,pass.trials(bad(1)).reason);
    end
    if ~pass.accepted, verified=~isempty(policy.names);break;end
    if round==1, startStyleChanged=pass.styleChanged; end
    if round==1 && pass.pinRepairLocalized
        % The displaced-tag contract is local: keep the other blocks fixed
        % during the stability confirmation instead of rerunning a broader
        % portfolio on the already repaired layer.
        args.Strategies="pin-repair";
    end
    routingOnly=routingOnly && pass.routingOnly;
    strategy=pass.strategy; r.trials=pass.trials;
    last=pass.file;
end
r.file='';r.previewScope='';r.accepted=false;r.strategy='';r.metrics=r.baseline;r.styleChanged=false;
r.stability=struct('verified',verified && ~r.cancelled,'source','uncached-portfolio','sweeps',numel(hist),'history',hist);
% A last routing pass may polish an earlier placement. Only promise a
% stationary diagram when *every* accepted step was routing only.
r.routingOnly=routingOnly && ~isempty(last);
[sEnd,gEnd]=simunanju.layout.diagramSignature(scope);
if ~strcmp(get_param(root,'Dirty'),'off') || ~strcmp(checksum,Simulink.getFileChecksum(file)) || ...
        ~isequaln(sEnd,sem0)||~isequaln(gEnd,geo0)||~isequaln(simunanju.layout.styleSnapshot(scope),style0)
    error('simunanju:preview:SourceChanged','输入在预览期间已更改；没有发布过期结果。');
end
if r.cancelled,r.reason='已取消，原图及输出目录未改动。';return;end
if isempty(last),if isempty(r.reason),r.reason='独立重算未找到通过全部门禁的改善。';end;return;end
if ~verified,r.reason='在稳定性复核上限内仍可继续改变，不发布未收敛结果。';return;end
% The terminating, unchanged sweep already loaded the saved winner from disk
% and checked its checksum and clean state. Keep that same owned handle for
% the independent final checks rather than replaying load callbacks again.
[s,g]=simunanju.layout.diagramSignature(at); actualStyle=simunanju.layout.styleSnapshot(at);
assert(isequaln(s,sem0)&&isequaln(actualStyle,goalStyle),'simunanju:preview:OutputMismatch','最终副本的语义或样式改变。');
if ~isempty(outside),assert(isequaln(outside,simunanju.layout.selectionGuard(at,names)),'simunanju:preview:OutputMismatch','选区外几何发生改变。');end
q=simunanju.metrics.layoutMetrics(at); [pass,why]=simunanju.metrics.qualityGate(r.baseline,q,strategy);
styleOnly=startStyleChanged && isequaln(g,geo0) && strcmp(why,'no measurable improvement');
if ~pass && ~styleOnly,r.reason=['相对原始输入未通过：' why];clear guard;return;end
if ~cumulativePlacement(geo0.positions,g.positions,sem0,policy,opts)
    r.reason='多轮累计几何不满足原始输入的固定位置、尺寸或位移约束；未发布。';clear guard;return
end
clear guard
if ~isfolder(opts.OutputDir),[ok,msg]=mkdir(opts.OutputDir);assert(ok,'simunanju:preview:Output','%s',msg);end
[ok,attr]=fileattrib(char(opts.OutputDir));assert(ok,'simunanju:preview:Output','Invalid output directory.');
dest=fullfile(attr.Name,[n '.slx']); assert(~isfile(dest)&&~bdIsLoaded(n),'simunanju:preview:Collision','Preview name collision.');
[ok,msg]=movefile(last,dest);assert(ok,'simunanju:preview:Publish','%s',msg);
r.accepted=true;r.file=dest;r.previewScope=at;r.metrics=q;r.strategy=strategy;r.styleChanged=startStyleChanged;r.sourceChecksum=checksum;
if styleOnly,r.reason='样式已按请求改变；几何完全相同。';else,r.reason=why;end
r.previewChecksum=Simulink.getFileChecksum(dest);
simunanju.layout.repeatReceipt('record',dest,suffix,key,s,g,actualStyle,r.previewChecksum);
if opts.OpenPreview,load_system(dest);open_system(at,'window');set_param(at,'ZoomFactor','FitSystem');end
end

function guard=ownLoad(file)
[~,n]=fileparts(file);assert(~bdIsLoaded(n),'simunanju:preview:Collision','Cannot own an already loaded scratch model.');
h=load_system(file);guard=onCleanup(@() close_system(h,0));
end

function ok=cumulativePlacement(a,b,s,p,o)
ok=isequal(size(a),size(b));if ~ok||isempty(a),return;end
wh0=a(:,3:4)-a(:,1:2);wh=b(:,3:4)-b(:,1:2);resize=any(wh~=wh0,2);
if any(wh(:,1)~=wh0(:,1)) || (~p.optimizeHeight&&any(resize)),ok=false;return;end
if ~strcmp(p.mode,'refine'),return;end
types=cellfun(@(v)v{2},s.blocks,'UniformOutput',false); fixed=ismember(types,{'Inport','Outport'});
if any(a(fixed,:)~=b(fixed,:),'all'),ok=false;return;end
d=b(:,1:2)-a(:,1:2);
for k=reshape(find(any(d~=0,2)),1,[])
    if resize(k), if d(k,1)~=0,ok=false;return;end;continue;end
    if ~simunanju.layout.withinRefineShift(a,k,d(k,:),types{k},o.RefineMaxShift),ok=false;return;end
end
end

function r=basicReport(file,scope,p,q)
r=struct('source',file,'scope',scope,'release',version('-release'),'accepted',false,'cancelled',false, ...
    'kind','full-model','mode',p.mode,'selection',p.requested,'eligibleBlocks',p.names,'excludedBlocks',p.excluded, ...
    'restricted',p.restricted,'optimizeBlockHeights',p.optimizeHeight,'styleChanged',false,'routingOnly',false,'reason','','strategy','', ...
    'baseline',q,'metrics',q,'file','','previewScope','','trials',struct('strategy',{},'accepted',{},'reason',{},'metrics',{},'seconds',{},'errorId',{}));
end
