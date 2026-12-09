classdef JumpSource < simunanju.actions.Action
    methods
        function s=metadata(~)
            s=struct('id','jumpSource','labelEN','Jump to Source', ...
                'labelZH','跳到源','category','analyze', ...
                'description','递归标记所选块的全部上游来源；与高亮来源共享遍历');
        end
        function tf=isEnabled(~,ctx), tf=ctx.hasSelection(); end
        function run(~,ctx)
            [blocks,~]=simunanju.analysis.upstreamBlocks(ctx.selectedHandles());
            simunanju.analysis.clearHighlights(ctx.SystemPath);
            simunanju.analysis.highlightFound(blocks);
        end
    end
end
