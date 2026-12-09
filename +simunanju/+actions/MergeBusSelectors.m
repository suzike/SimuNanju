classdef MergeBusSelectors < simunanju.actions.Action
%MERGEBUSSELECTORS Merge same-source Bus Selectors into the first selection.
    methods
        function s=metadata(~)
            s=struct('id','mergeBusSelectors', ...
                'labelEN','Merge Bus Selectors', ...
                'labelZH','合并总线选择器','category','bus', ...
                'description','合并读同一总线源端口的多个 Bus Selector，输出取并集并保留全部目的地；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&numel(ctx.selectedHandles())>=2; end
        function run(~,ctx)
            r=simunanju.ops.mergeBusSelectors(ctx,ctx.selectedHandles());
            fprintf('合并 Bus Selector：%s（%d 个信号，删除 %d 个选择器）\n', ...
                r.merged,numel(r.signals),numel(r.removed));
        end
    end
end
