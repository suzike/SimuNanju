classdef BreakSubsystem < simunanju.actions.Action
%BREAKSUBSYSTEM Expand the selected subsystem into its parent system.
    methods
        function s=metadata(~)
            s=struct('id','breakSubsystem','labelEN','Break Subsystem', ...
                'labelZH','打散子系统','category','partition', ...
                'description','把所选子系统展开到上一层，保留连接；可撤销并恢复端口顺序/名称');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            r=simunanju.ops.breakSubsystem(ctx,ctx.selectedHandles());
            fprintf('打散子系统：%s（%d 个内容块）\n',r.expanded,numel(r.blocks));
        end
    end
end
