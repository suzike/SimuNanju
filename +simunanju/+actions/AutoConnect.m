classdef AutoConnect < simunanju.actions.Action
    properties
        IgnoreCase (1,1) logical = false
    end
    methods
        function s=metadata(~)
            s=struct('id','autoConnect','labelEN','Auto Connect', ...
                'labelZH','按端口名自动连线','category','signalRouting', ...
                'description','按端口名匹配子系统/端口块，唯一匹配且未连接时自动连线；选中单个块时只连与该块相关的线');
        end
        function tf=isEnabled(~,ctx)
            tf=menuScope(ctx.SystemPath,ctx.Selection,ctx.SelectedLines);
        end
        function schema=menuItem(obj,cbInfo)
            schema=menuItem@simunanju.actions.Action(obj,cbInfo);
            schema.state='Disabled';
            try
                ui=cbInfo.uiObject;
                if ~(isa(ui,'Simulink.BlockDiagram') || isa(ui,'Simulink.SubSystem')), return; end
                sys=getfullname(ui.Handle);
                [selection,lines]=simunanju.Context.diagramSelection(sys);
                if menuScope(sys,selection,lines), schema.state='Enabled'; end
            catch
                % 编辑器已关闭或无法读取选择时，不得假定是空画布。
                return
            end
        end
        function run(obj,ctx)
            [ok,scope]=menuScope(ctx.SystemPath,ctx.Selection,ctx.SelectedLines);
            if ~ok
                error('simunanju:autoConnect:Selection','请清空选择以连接本层，或只选择本层的一个块。');
            end
            report=simunanju.ops.autoConnect(ctx,struct('IgnoreCase',obj.IgnoreCase,'Scope',scope));
            announce(report);
        end
    end
end

function [ok,scope]=menuScope(sys,selection,lines)
% Only a genuinely empty selection may request a whole-layer pass.
ok=false; scope='';
if ~(strlength(sys)>0) || ~isempty(lines), return; end
if isempty(selection)
    % A selected note is not a request to wire this entire diagram.
    notes=find_system(char(sys),'SearchDepth',1,'FindAll','on','FollowLinks','off', ...
        'LookUnderMasks','all','Type','annotation','Selected','on');
    ok=isempty(notes); return
end
if ~isscalar(selection), return; end
block=selection{1};
if isstring(block) && isscalar(block) && ~ismissing(block), block=char(block); end
if ~((ischar(block) && isrow(block)) || (isnumeric(block) && isscalar(block) && isreal(block) && isfinite(block)))
    return
end
try
    if ~strcmpi(get_param(block,'Type'),'block') || ~strcmp(get_param(block,'Parent'),sys), return; end
    scope=getfullname(block);
    ok=~isempty(scope);
catch
    % A deleted block or stale path is still a selection, not a blank canvas.
end
end

function announce(report)
% The pass used to discard its own findings, so an ambiguous name failed
% silently. Print what happened and warn once when a name was ambiguous.
if ~isempty(report.added)
    fprintf('SimuNanju 自动连线：新增 %d 条。\n',numel(report.added));
end
if ~isempty(report.ambiguous)
    warning('SimuNanju:autoConnect:Ambiguous', ...
        '以下端口名匹配到多个来源，未连线：%s',strjoin(report.ambiguous,", "));
end
if ~isempty(report.skippedDefaultNames)
    fprintf('SimuNanju 自动连线：跳过 %d 个默认/空端口名（In1、Out4 等不参与匹配）。\n', ...
        numel(report.skippedDefaultNames));
end
end
