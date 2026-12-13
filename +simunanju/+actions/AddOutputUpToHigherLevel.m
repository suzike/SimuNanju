classdef AddOutputUpToHigherLevel < simunanju.actions.Action
%ADDOUTPUTUPTOHIGHERLEVEL Add an output signal up to an ancestor system.
    methods
        function s=metadata(~)
            s=struct('id','addOutputUpToHigherLevel', ...
                'labelEN','Add Output Signal up to Higher Level', ...
                'labelZH','向上层引出输出信号','category','signalRouting', ...
                'description','为当前子系统新增输出端口并向上引出到所选上级系统；可选连接所选源块；可撤销');
        end
        function tf=isEnabled(~,ctx)
            tf=strlength(ctx.SystemPath)>0&&strcmp(get_param(char(ctx.SystemPath),'Type'),'block');
        end
        function run(~,ctx)
            if isfield(ctx.Options,'Name')
                name=strtrim(string(ctx.Options.Name));
            else
                answer=inputdlg({'新端口/信号名称：'},'向上层引出输出信号',[1 50],{'sig'});
                if isempty(answer), return; end
                name=strtrim(string(answer{1}));
            end
            if strlength(name)==0, name="sig"; end
            source=[];
            sel=ctx.selectedHandles();
            if ~isempty(sel)
                h=sel(1);
                if strcmp(get_param(h,'Parent'),char(ctx.SystemPath))
                    ph=get_param(h,'PortHandles');
                    if any(arrayfun(@(p) get_param(p,'Line')<=0,ph.Outport))
                        source=h;
                    end
                end
            end
            opts=ctx.Options; opts.Name=name; opts.SourceBlock=source;
            r=simunanju.ops.addOutputUpToHigherLevel(ctx,opts);
            if strlength(r.level)>0
                fprintf('向上层引出输出信号：%s → %s（%d 个端口块）\n', ...
                    name,r.level,numel(r.blocks));
            end
        end
    end
end
