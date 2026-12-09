classdef JumpDestinations < simunanju.actions.Action
    methods
        function s=metadata(~)
            s=struct('id','jumpDestinations','labelEN','Jump to Usage Destinations', ...
                'labelZH','跳到使用点','category','analyze', ...
                'description','递归标记所选块的全部下游使用目标（只读）');
        end
        function tf=isEnabled(~,ctx), tf=ctx.hasSelection(); end
        function run(~,ctx)
            [blocks,~]=simunanju.analysis.downstreamBlocks(ctx.selectedHandles());
            simunanju.analysis.clearHighlights(ctx.SystemPath);
            simunanju.analysis.highlightFound(blocks);
        end
    end
end
