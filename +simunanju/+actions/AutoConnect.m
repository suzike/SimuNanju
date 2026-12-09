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
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0; end
        function run(obj,ctx)
            report=simunanju.ops.autoConnect(ctx,struct('IgnoreCase',obj.IgnoreCase, ...
                'Scope',menuScope(ctx)));
            announce(report);
        end
    end
end

function scope=menuScope(ctx)
% One selected direct child scopes the pass to lines touching that block.
% Two or more selected blocks stay whole-layer: silently picking one would
% connect a different set than the user sees selected.
scope='';
h=ctx.selectedHandles();
if numel(h)~=1, return; end
parent=get_param(h,'Parent');
if ~strcmp(getfullname(parent),char(ctx.SystemPath)), return; end
scope=getfullname(h);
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
