classdef MoveBlocksDown < simunanju.actions.Action
%MOVEBLOCKSDOWN Move self-contained selected blocks into a child subsystem.
    methods
        function s=metadata(~)
            s=struct('id','moveBlocksDown','labelEN','Move Blocks Down', ...
                'labelZH','向下移动块','category','partition', ...
                'description','把所选自包含块组移入当前系统的子子系统，保留组内连线与参数；有外部连接时拒绝；可撤销');
        end
        function tf=isEnabled(~,ctx)
            tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection();
        end
        function run(~,ctx)
            r=simunanju.ops.moveBlocksDown(ctx,ctx.selectedHandles(),ctx.Options);
            if isfield(r,'moved')&&~isempty(r.moved)
                fprintf('向下移动块：%d 个 → %s\n',numel(r.moved),r.to);
            end
        end
    end
end
