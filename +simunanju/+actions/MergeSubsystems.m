classdef MergeSubsystems < simunanju.actions.Action
%MERGESUBSYSTEMS Merge one selected subsystem into the other.
    methods
        function s=metadata(~)
            s=struct('id','mergeSubsystems','labelEN','Merge Subsystems', ...
                'labelZH','合并子系统','category','partition', ...
                'description','把一个子系统内容并入另一个，保留内部连线与外部连接；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&numel(ctx.selectedHandles())==2; end
        function run(~,ctx)
            if isfield(ctx.Options,'IntoIndex')
                into=ctx.Options.IntoIndex;
            else
                choice=questdlg('合并方向：','合并子系统', ...
                    '第一个并入第二个','第二个并入第一个','取消','第一个并入第二个');
                if isempty(choice)||strcmp(choice,'取消'), return; end
                if strcmp(choice,'第一个并入第二个'), into=2; else, into=1; end
            end
            r=simunanju.ops.mergeSubsystems(ctx,ctx.selectedHandles(),struct('IntoIndex',into));
            fprintf('合并子系统：%s → %s\n',r.source,r.target);
        end
    end
end
