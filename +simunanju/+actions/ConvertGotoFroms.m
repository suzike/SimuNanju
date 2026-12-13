classdef ConvertGotoFroms < simunanju.actions.Action
%CONVERTGOTOFROMS Convert Goto/From virtual connections to real signal lines.
    methods
        function s=metadata(~)
            s=struct('id','convertGotoFroms', ...
                'labelEN','Convert Goto/Froms to Lines', ...
                'labelZH','Goto/From 转真实连线','category','signalRouting', ...
                'description','把可解析的 Goto/From 连接替换为真实信号线，支持跨层和链式连接；不猜测无效标签');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0; end
        function run(~,ctx)
            sel=ctx.selectedHandles();
            report=simunanju.ops.convertGotoFroms(ctx,sel);
            fprintf('Goto/From 转真实连线：%d 个标签，删除 %d 个 Goto、%d 个 From，新增 %d 条线\n', ...
                numel(report.convertedTags),numel(report.removedGotos), ...
                numel(report.removedFroms),report.addedLines);
            for k=1:numel(report.skipped)
                fprintf('  跳过 %s\n',report.skipped(k));
            end
        end
    end
end
