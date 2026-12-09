classdef HighlightSources < simunanju.actions.Action
    methods
        function s=metadata(~)
            s=struct('id','highlightSources','labelEN','Highlight to all Sources', ...
                'labelZH','高亮所有来源','category','analyze', ...
                'description','递归标记所选块的全部上游信号源（只读）');
        end
        function tf=isEnabled(~,ctx), tf=ctx.hasSelection(); end
        function run(~,ctx)
            [blocks,~]=simunanju.analysis.upstreamBlocks(ctx.selectedHandles());
            simunanju.analysis.clearHighlights(ctx.SystemPath);
            simunanju.analysis.highlightFound(blocks);
        end
    end
end
