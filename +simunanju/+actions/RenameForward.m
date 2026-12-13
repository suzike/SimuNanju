classdef RenameForward < simunanju.actions.Action
%RENAMEFORWARD Rename the selected signal and its named ports downstream.
    methods
        function s=metadata(~)
            s=struct('id','renameSignalForward', ...
                'labelEN','Rename Signal and Ports Forward', ...
                'labelZH','信号/端口前向改名','category','interface', ...
                'description','沿信号下游传播改名，跨子系统边界同步端口名，模型引用与库引用处停止');
        end
        function tf=isEnabled(~,ctx)
            tf=strlength(ctx.SystemPath)>0 && xor(ctx.hasSelection(),~isempty(ctx.SelectedLines));
        end
        function run(~,ctx)
            sel=ctx.selectedHandles();
            if isempty(sel),sel=ctx.SelectedLines;end
            plan=simunanju.ops.renameForward(ctx,sel,struct('PlanOnly',true));
            if plan.lineCount==0
                error('simunanju:rename:NoSignal','The selection has no connected signal to rename.');
            end
            if isfield(ctx.Options,'NewName')
                simunanju.ops.renameForward(ctx,sel,struct('NewName',ctx.Options.NewName,'OldName',plan.oldName));return
            end
            prompt=sprintf('旧信号：%s\n受影响信号段：%d\n将改名的端口：%d', ...
                plan.oldName,plan.lineCount,numel(plan.ports));
            if ~isempty(plan.boundaries)
                prompt=sprintf('%s\n中断点：%d（模型引用/库引用/变体/Goto/From）', ...
                    prompt,numel(plan.boundaries));
            end
            answer=inputdlg({char(prompt),'新名称：'},'信号/端口前向改名',[3 80], ...
                {char(plan.oldName),char(plan.oldName)});
            if isempty(answer), return; end
            newName=strtrim(string(answer{2}));
            if strlength(newName)==0, return; end
            detail=sprintf('信号：%s → %s\n信号段：%d\n端口：%d', ...
                plan.oldName,newName,plan.lineCount,numel(plan.ports));
            if ~isempty(plan.ports)
                show=plan.ports(1:min(8,numel(plan.ports)));
                detail=sprintf('%s\n%s',detail,strjoin(show,newline));
                if numel(plan.ports)>8
                    detail=sprintf('%s\n… 另有 %d 个',detail,numel(plan.ports)-8);
                end
            end
            if ~isempty(plan.boundaries)
                detail=sprintf('%s\n将在 %d 个中断点停止（不会进入）。', ...
                    detail,numel(plan.boundaries));
            end
            choice=questdlg(char(detail),'确认前向改名','执行','取消','执行');
            if ~strcmp(choice,'执行'), return; end
            report=simunanju.ops.renameForward(ctx,sel, ...
                struct('NewName',newName,'OldName',plan.oldName));
            fprintf('前向改名：%s → %s，%d 段线，%d 个端口', ...
                report.oldName,report.newName,report.lineCount,numel(report.ports));
            if ~isempty(report.boundaries)
                fprintf('，%d 个中断点',numel(report.boundaries));
            end
            fprintf('\n');
        end
    end
end
