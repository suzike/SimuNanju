classdef ClearHighlights < simunanju.actions.Action
    methods
        function s=metadata(~)
            s=struct('id','clearHighlights','labelEN','Clear Find Highlights', ...
                'labelZH','清除高亮','category','analyze', ...
                'description','清除本工具与 find_system 留下的 find 高亮（只读）');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0; end
        function run(~,ctx), simunanju.analysis.clearHighlights(ctx.SystemPath); end
    end
end
