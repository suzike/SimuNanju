classdef FindSignalByName < simunanju.actions.Action
    methods
        function s=metadata(~)
            s=struct('id','findSignalByName','labelEN','Search Signal by Name', ...
                'labelZH','按名称查找信号','category','analyze', ...
                'description','在当前模型中按名称查找并高亮信号（只读）');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0; end
        function run(~,ctx)
            query="";
            if isfield(ctx.Options,'Query'), query=string(ctx.Options.Query); end
            if strlength(query)==0
                answer=inputdlg('信号名称（不区分大小写的子串）','按名称查找信号',1,{''});
                if isempty(answer), return; end
                query=string(answer{1});
            end
            rows=simunanju.analysis.findSignalsByName(ctx.SystemPath,query);
            simunanju.analysis.clearHighlights(ctx.SystemPath);
            if ~isempty(rows), simunanju.analysis.highlightFound([rows.line]); end
        end
    end
end
