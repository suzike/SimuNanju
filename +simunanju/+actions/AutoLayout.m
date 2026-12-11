classdef AutoLayout < simunanju.actions.Action
%AUTOLAYOUT Lay out the current layer and write the result back into the model.
%   One click arranges the open subsystem, the way MoRe does: blocks move and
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
bar=[]; busyName='SimuNanjuLayoutBusy';
if isappdata(groot,busyName), showNotice(interactive,'已有布局预览正在运行。');return;end
setappdata(groot,busyName,true); unlock=onCleanup(@() clearBusy(busyName));
if interactive
    bar=waitbar(0,'读取当前图层…','Name','SimuNanju · 自动布局', ...
        'CreateCancelBtn',@stopRequested,'CloseRequestFcn',@stopRequested);
    dismiss=onCleanup(@() closeProgress(bar));
    setappdata(bar,'SimuNanjuCancel',false); drawnow;
end
prefs=simunanju.layoutPreferences(); mode='auto'; optHeight=prefs.OptimizeAutoHeights;
if strcmp(obj.id(),'refineLayout'),mode='refine';optHeight=prefs.OptimizeRefineHeights;end
flags={'OpenPreview',false,'HGap',obj.HGap,'VGap',obj.VGap,'PortMargin',obj.PortMargin, ...
       'Mode',mode,'Selection',selection,'IncludeBlocksWithoutPorts',prefs.IncludeBlocksWithoutPorts, ...
       'OptimizeBlockHeights',optHeight,'RefineMaxShift',prefs.RefineMaxShift, ...
       'ApplyStyle',prefs.ApplyStyle,'Style',prefs.Style,'OrderIterations',obj.OrderIterations, ...
       'OnProgress',@progress,'IsCancelled',@stopped};
root=bdroot(scope);
try
    if strcmp(get_param(root,'Dirty'),'on') || ~isfile(get_param(root,'FileName'))
        r=simunanju.previewCurrentDiagram(scope,flags{:});
    else
        r=simunanju.previewLayout(scope,flags{:});
    end
catch ME
    clear dismiss unlock
    expected={'Running','ExternalContext','ProtectedScope','UnsupportedModel','PortKind','Dangling','CopyMismatch','CopyGeometry','SourceChanged'};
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
        if dryRun
            fprintf('[SimuNanju] 试运行：未写回模型。预览副本：%s\n',r.file);
        else
            try
                ap=simunanju.applyLayoutInPlace(r,ctx);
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
            b=r.baseline; clean=b.numBlockOverlaps==0&&b.numLinesCrossingBlocks==0&& ...
                b.numNonOrthogonalSegments==0&&b.numCrossings==0;
            if clean
                text=['原图已满足质量门（0 重叠 / 0 穿块 / 0 非正交 / 0 交叉），' ...
                    '没有更优候选；已保留原图。'];
            else
                text='没有候选通过全部质量检查；已保留原图。';
            end
            shown=0;
            for k=1:numel(r.trials)
                if isempty(r.trials(k).reason), continue; end
                text=[text newline '• ' r.trials(k).strategy ': ' r.trials(k).reason];
                shown=shown+1;
                if shown>=3, break; end
            end
            if isempty(r.trials), text=[text newline '（没有运行任何策略）']; end
            showNotice(interactive,text);
        end
    end
    function progress(k,n,label)
        if isgraphics(bar)
            waitbar(k/max(1,n),bar,sprintf('%d / %d　%s',k,n,label)); drawnow limitrate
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
