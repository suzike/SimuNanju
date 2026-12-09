classdef CreateInMap < simunanju.actions.Action
%CREATEINMAP Create InMap subsystems for bus inputs of the selected subsystem.
    methods
        function s=metadata(~)
            s=struct('id','createInMap','labelEN','Create InMap', ...
                'labelZH','创建 InMap','category','interface', ...
                'description','为子系统的总线输入生成只含实际使用元素的 InMap 子系统；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            sel=ctx.selectedHandles();
            if numel(sel)~=1||~strcmp(get_param(sel(1),'BlockType'),'SubSystem')
                error('simunanju:inmap:NotSubsystem','Select exactly one subsystem block.');
            end
            r=simunanju.ops.createInMap(ctx,sel(1));
            fprintf('创建 InMap：%d 个（%s）\n',numel(r.created),strjoin(r.ports,", "));
        end
    end
end
