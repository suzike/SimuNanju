classdef AutoLayout < simunanju.actions.Action
%AUTOLAYOUT Lay out the current layer and write the result back into the model.
%   One click arranges the open subsystem: blocks move and
%   lines re-route in the diagram you are looking at, as a single undo entry.
    properties
        HGap (1,1) double = 70
        VGap (1,1) double = 40
        PortMargin (1,1) double = 80
        OrderIterations (1,1) double = 8
    end
    methods
        function s = metadata(~)
            s = struct('id','autoLayout','labelEN','Auto Layout', ...
                'labelZH','自动布局','category','layout', ...
                'description','直接排布当前层或框选区域并写回模型；一次撤销可回到原状。');
        end
        function modes = strategies(~)
            modes = strings(1,0); % default portfolio in previewLayout
        end
        function tf = isEnabled(~,ctx)
            tf = strlength(ctx.SystemPath)>0;
        end
        function run(obj,ctx)
            interactive=usejava('desktop') && ~ctx.DryRun;
            scope=char(ctx.SystemPath);
            % Selecting a subsystem treats it as a block in this layer. Enter
            % it first to arrange its contents. An empty selection means all.
            menuPreview(obj,scope,ctx.selectedHandles(),interactive,ctx.DryRun,ctx);
        end
    end
end

function menuPreview(obj,scope,selection,interactive,dryRun,ctx)
% Simulink edits must stay in the connected desktop. Pump UI callbacks only at
% candidate/checkpoint boundaries; do not launch a second MATLAB process.
persistent lastAuto
bar=[]; busyName='SimuNanjuLayoutBusy';
if isappdata(groot,busyName), showNotice(interactive,'已有布局预览正在运行。');return;end
setappdata(groot,busyName,true); unlock=onCleanup(@() clearBusy(busyName));
if interactive
    meta=obj.metadata();
    bar=waitbar(0,'读取当前图层…','Name',['SimuNanju · ' meta.labelZH], ...
        'CreateCancelBtn',@stopRequested,'CloseRequestFcn',@stopRequested);
    dismiss=onCleanup(@() closeProgress(bar));
    setappdata(bar,'SimuNanjuCancel',false); drawnow;
end
% A layer that is a port harness (ports plus one big subsystem) has nothing to
% arrange. Saying so, and naming the subsystem that does, is the difference
% between "the tool did nothing" and a usable next step.
complete=strcmp(obj.id(),'completeLayout');
if ~complete
    hint=emptyLayerHint(scope,isempty(selection) && strcmp(obj.id(),'autoLayout'));
    if ~isempty(hint)
        clear dismiss unlock
        showNotice(interactive,hint); return
    end
end
prefs=simunanju.layoutPreferences(); mode='auto'; optHeight=prefs.OptimizeAutoHeights;
if complete,mode='complete';end
if strcmp(obj.id(),'refineLayout'),mode='refine';optHeight=prefs.OptimizeRefineHeights;end
flags={'OpenPreview',false,'HGap',obj.HGap,'VGap',obj.VGap,'PortMargin',obj.PortMargin, ...
       'Mode',mode,'Selection',selection,'IncludeBlocksWithoutPorts',prefs.IncludeBlocksWithoutPorts, ...
       'OptimizeBlockHeights',optHeight,'RefineMaxShift',prefs.RefineMaxShift, ...
       'ApplyStyle',prefs.ApplyStyle,'Style',prefs.Style,'OrderIterations',obj.OrderIterations, ...
       'OnProgress',@progress,'IsCancelled',@stopped};
if complete,flags=[flags {'OptimizeRefineHeights',prefs.OptimizeRefineHeights}];end
root=bdroot(scope);
try
    if strcmp(get_param(root,'Dirty'),'on') || ~isfile(get_param(root,'FileName'))
        try
            r=simunanju.previewCurrentDiagram(scope,flags{:});
        catch err
            if ~strcmp(err.identifier,'simunanju:preview:ChartCopy') || ~strcmp(mode,'refine') || ...
                    dryRun || ~isempty(selection) || ~prefs.IncludeBlocksWithoutPorts || prefs.ApplyStyle || ...
                    ~strcmp(scope,root) || isempty(lastAuto)
                rethrow(err);
            end
            r=resumeRouting(lastAuto,scope,ctx,flags);
        end
    else
        r=simunanju.previewLayout(scope,flags{:});
    end
catch ME
    clear dismiss unlock
    expected={'Running','ExternalContext','ProtectedScope','ChartCopy','UnsupportedModel','PortKind','Dangling','CopyMismatch','CopyGeometry','SourceChanged','OutputMismatch'};
    if interactive && any(strcmp(ME.identifier,strcat('simunanju:preview:',expected)))
        showNotice(true,ME.message); return
    end
    rethrow(ME);
end
clear dismiss unlock
if r.cancelled
    fprintf('[SimuNanju] 已取消；原图未改动。\n'); return
end
    if r.accepted
        fprintf('[SimuNanju] %s | 重叠 %d→%d，穿块 %d→%d，交叉 %d→%d，折弯 %d→%d。\n', ...
            r.strategy,r.baseline.numBlockOverlaps,r.metrics.numBlockOverlaps,r.baseline.numLinesCrossingBlocks, ...
            r.metrics.numLinesCrossingBlocks,r.baseline.numCrossings,r.metrics.numCrossings,r.baseline.numBends,r.metrics.numBends);
        if complete
            fprintf('[SimuNanju] %s；另避让 %d 处文字标注。\n',r.reason,r.movedNotes);
            if ~isempty(r.noteReason),fprintf('[SimuNanju] %s\n',r.noteReason);end
        end
        if dryRun
            fprintf('[SimuNanju] 试运行：未写回模型。预览副本：%s\n',r.file);
        else
            try
                ap=simunanju.applyLayoutInPlace(r,ctx);
                lastAuto=[];
                if ap.undo && strcmp(mode,'auto') && strcmp(scope,root) && ~r.restricted && ...
                        strcmp(r.kind,'full-model') && r.metrics.numBlocks<=200
                    % One session-local receipt, never an editable copy of the live model.
                    st=ctx.undoStack();
                    lastAuto=struct('scope',scope,'stack',st,'depth',st.depth(), ...
                        'source',r.source,'sourceChecksum',r.sourceChecksum, ...
                        'file',r.file,'previewChecksum',r.previewChecksum);
                end
                fprintf('[SimuNanju] %s。\n',ap.reason);
            catch ME
                showNotice(interactive,['布局已算出，但没能写回模型：' ME.message ...
                    newline '预览副本保留在：' r.file]);
            end
        end
    else
        for k=1:numel(r.trials),fprintf('[SimuNanju] %s: %s\n',r.trials(k).strategy,r.trials(k).reason);end
        if ~isempty(r.trials) && all(~cellfun(@isempty,{r.trials.errorId}))
            showNotice(interactive,['所有候选均执行失败；原图未改动。' newline r.trials(1).reason]);
        else
            b=r.baseline; source='已保存的图层';
            if isfield(r,'liveBaseline'),b=r.liveBaseline;source='当前未保存画布';end
            span='整层';if ~isempty(selection),span=sprintf('选中 %d 个块',numel(selection));end
            text=sprintf('未改动：%s（%s，%s）\n重叠 %d，穿块 %d，斜线 %d，交叉 %d，折弯 %d。', ...
                scope,source,span,b.numBlockOverlaps,b.numLinesCrossingBlocks,b.numNonOrthogonalSegments,b.numCrossings,b.numBends);
            if ~isempty(r.reason),text=[text newline r.reason];end
            reasons=string({r.trials.reason});
            relevant=startsWith(reasons,'regression:') | contains(reasons,'拒绝') | ...
                strcmp({r.trials.strategy},'pin-repair');
            show=find(relevant & strlength(reasons)>0,3);
            for k=reshape(show,1,[])
                text=[text newline '• ' r.trials(k).strategy ': ' r.trials(k).reason]; %#ok<AGROW>
            end
            if isempty(show) && b.numBends>0 && ~b.numBlockOverlaps && ~b.numLinesCrossingBlocks
                text=[text newline '剩余折弯未找到满足约束的直连方案。'];
            end
            showNotice(interactive,text);
        end
    end
    function progress(k,n,label)
        if isgraphics(bar)
            if complete, text=char(label);else, text=sprintf('%d / %d　%s',k,n,label);end
            waitbar(k/max(1,n),bar,text); drawnow limitrate
        end
    end
    function stopRequested(~,~)
        if isgraphics(bar), setappdata(bar,'SimuNanjuCancel',true); end
    end
    function tf=stopped()
        if interactive, drawnow limitrate; end
        tf=interactive && (~isgraphics(bar) || isequal(getappdata(bar,'SimuNanjuCancel'),true));
    end
end
function r=resumeRouting(prev,scope,ctx,flags)
% A chart cannot be copied out of a dirty diagram. Instead, use the saved
% Auto result that was just applied, only while it matches the entire canvas.
% No chart copying, no block moves, and no implicit save of the live model.
msg='当前图或上一次自动布局副本已改变，不能接续精修。请在已保存的 SLX 副本上运行。';
st=ctx.undoStack();
assert(strcmp(prev.scope,scope) && prev.stack==st && st.canUndo() && st.depth()==prev.depth && ...
    strcmp(prev.source,get_param(scope,'FileName')) && isfile(prev.source) && isfile(prev.file) && ...
    strcmp(prev.sourceChecksum,Simulink.getFileChecksum(prev.source)) && ...
    strcmp(prev.previewChecksum,Simulink.getFileChecksum(prev.file)), ...
    'simunanju:preview:SourceChanged','%s',msg);
[~,name]=fileparts(prev.file);
assert(~bdIsLoaded(name),'simunanju:preview:SourceChanged','请先关闭上次预览副本，或在已保存的副本上精修。');
% Avoid searching for a dictionary beside a temporary preview that has
% already been moved once. Never copy a dictionary over a caller's file.
folder=tempname; [ok,why,id]=mkdir(folder); assert(ok && isempty(id),'%s',why);
clean=onCleanup(@()rmdir(folder,'s'));
file=fullfile(folder,[name '.slx']); copyfile(prev.file,file);
dd=get_param(scope,'DataDictionary');
if ~isempty(dd)
    [parent,base,ext]=fileparts(dd);
    src=fullfile(fileparts(prev.source),dd);
    assert(isempty(parent) && strcmpi(ext,'.sldd') && isfile(src), ...
        'simunanju:preview:ExternalContext','接续精修需要源文件同目录的主数据字典。');
    copyfile(src,fullfile(folder,[base ext]));
end
assert(strcmp(prev.previewChecksum,Simulink.getFileChecksum(file)), ...
    'simunanju:preview:SourceChanged','%s',msg);
h=load_system(file); owned=onCleanup(@()close_system(h,0));
[s,g,b]=simunanju.layout.diagramSignature(scope); style=simunanju.layout.styleSnapshot(scope);
[ss,gg,bb]=simunanju.layout.diagramSignature(name);
assert(isequaln(s,ss) && isequaln(g,gg) && isequal(b,bb) && ...
    isequaln(style,simunanju.layout.styleSnapshot(name)) && ...
    isequaln(simunanju.layout.selectionGuard(scope,strings(0,1)),simunanju.layout.selectionGuard(name,strings(0,1))), ...
    'simunanju:preview:SourceChanged','%s',msg);
r=simunanju.previewLayout(name,flags{:},'Strategies',["fan-two-sided","quiet-channels"]);
% Recheck after the progress callback has had a chance to pump editor events.
if ~r.accepted,return;end
assert(r.routingOnly && st.canUndo() && st.depth()==prev.depth && ...
    strcmp(get_param(scope,'Dirty'),'on') && strcmp(prev.source,get_param(scope,'FileName')) && ...
    strcmp(prev.sourceChecksum,Simulink.getFileChecksum(prev.source)) && ...
    strcmp(prev.previewChecksum,Simulink.getFileChecksum(prev.file)), ...
    'simunanju:preview:SourceChanged','%s',msg);
r.kind='diagram-only'; r.sourceScope=scope; r.cloneBlockOffset=[0 0];
r.liveSignature=s; r.liveGeometry=g; r.liveStyle=style;
end

function closeProgress(bar)
if isgraphics(bar),delete(bar);end
end
function clearBusy(name)
if isappdata(groot,name),rmappdata(groot,name);end
end
function showNotice(interactive,text)
fprintf('[SimuNanju] %s\n',text);
if interactive, msgbox(text,'SimuNanju · 自动布局','help','non-modal');end
end

function msg = emptyLayerHint(scope,allowPortChains)
msg = '';
try
    g = simunanju.layout.buildGraph(scope);
catch
    return
end
if ~isempty(g.edges), return; end
% Interface-to-tag and interface-to-switch wires are real even when the
% induced graph has no core-to-core edge. A collision is also actionable.
if ~isempty(get_param(scope,'Lines')),return;end
if numel(g.allBlocks)>1
    q=simunanju.metrics.layoutMetrics(scope);
    if q.numBlockOverlaps>0,return;end
end
% A bank In -> unary stage -> Out has no core-to-core edge, yet has real
% paths to straighten. Don't turn a negative core-graph test into a no-op.
if allowPortChains && simunanju.layout.portChainOrder(scope,struct('Probe',true)), return; end
subs = find_system(scope,'SearchDepth',1,'Type','block','BlockType','SubSystem','Parent',scope);
best = ''; bestE = 0; bestN = 0;
for k = 1:numel(subs)
    try
        gs = simunanju.layout.buildGraph(subs{k});
    catch
        continue
    end
    if size(gs.edges,1) > bestE
        bestE = size(gs.edges,1); best = subs{k}; bestN = numel(gs.blocks);
    end
end
if bestE >= 5
    msg = sprintf(['当前层没有可排的信号图（%d 个块、图边 0）；真正的逻辑在子系统中：%s（%d 块、%d 条边）。' ...
        '请进入该子系统后再执行自动布局。'], numel(g.blocks), best, bestN, bestE);
else
    msg = sprintf('当前层没有可排的信号图（%d 个块、图边 0）；这里只有端口或孤立块，自动布局不会改动任何东西。', numel(g.blocks));
end
end
