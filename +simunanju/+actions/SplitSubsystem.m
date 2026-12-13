classdef SplitSubsystem < simunanju.actions.Action
%SPLITSUBSYSTEM Move selected blocks into a new subsystem beside the current one.
    methods
        function s=metadata(~)
            s=struct('id','splitSubsystem','labelEN','Split Subsystem', ...
                'labelZH','拆分子系统','category','partition', ...
                'description','把所选块移入新建子系统并提升为当前系统的并行兄弟；边界信号自动补端口；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            if isfield(ctx.Options,'Name')
                name=strtrim(string(ctx.Options.Name));
            else
                answer=inputdlg({'新子系统名称：'},'拆分子系统',[1 40],{'Subsystem'});
                if isempty(answer), return; end
                name=strtrim(string(answer{1}));
            end
            if strlength(name)==0, name="Subsystem"; end
            r=simunanju.ops.splitSubsystemParallel(ctx,ctx.selectedHandles(), ...
                struct('Name',name));
            fprintf('拆分子系统（并行）：%s → %s\n',r.sourceSystem,r.created);
        end
    end
end
