classdef MoveBlocksUp < simunanju.actions.Action
%MOVEBLOCKSUP Move self-contained selected blocks to the parent system.
    methods
        function s=metadata(~)
            s=struct('id','moveBlocksUp','labelEN','Move Blocks Up', ...
                'labelZH','向上移动块','category','partition', ...
                'description','把所选自包含块组移到上一层，保留组内连线与参数；有外部连接时拒绝；可撤销');
        end
        function tf=isEnabled(~,ctx)
            tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection()&& ...
                strcmp(get_param(char(ctx.SystemPath),'Type'),'block');
        end
        function run(~,ctx)
            r=simunanju.ops.moveBlocksUp(ctx,ctx.selectedHandles());
            fprintf('向上移动块：%d 个 → %s\n',numel(r.moved),r.to);
        end
    end
end
