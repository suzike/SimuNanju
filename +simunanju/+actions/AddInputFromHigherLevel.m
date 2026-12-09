classdef AddInputFromHigherLevel < simunanju.actions.Action
%ADDINPUTFROMHIGHERLEVEL Add an input signal from an ancestor system.
    methods
        function s=metadata(~)
            s=struct('id','addInputFromHigherLevel', ...
                'labelEN','Add Input Signal from Higher Level', ...
                'labelZH','从上层引入输入信号','category','signalRouting', ...
                'description','为当前子系统新增输入端口，并从所选上级系统补齐沿途端口与连线；可撤销');
        end
        function tf=isEnabled(~,ctx)
            tf=strlength(ctx.SystemPath)>0&&strcmp(get_param(char(ctx.SystemPath),'Type'),'block');
        end
        function run(~,ctx)
            answer=inputdlg({'新端口/信号名称：'},'从上层引入输入信号',[1 50],{'sig'});
            if isempty(answer), return; end
            name=strtrim(string(answer{1}));
            if strlength(name)==0, name="sig"; end
            r=simunanju.ops.addInputFromHigherLevel(ctx,struct('Name',name));
            if strlength(r.level)>0
                fprintf('从上层引入输入信号：%s → %s（%d 个端口块）\n', ...
                    name,r.level,numel(r.blocks));
            end
        end
    end
end
