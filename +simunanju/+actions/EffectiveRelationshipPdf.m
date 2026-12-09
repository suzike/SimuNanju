classdef EffectiveRelationshipPdf < simunanju.actions.Action
    methods
        function s=metadata(~)
            s=struct('id','effectiveRelationshipPdf','labelEN','Show Effective Relationship', ...
                'labelZH','生成有效关系 PDF','category','analyze', ...
                'description','为当前子系统的每个输入/输出列出有效依赖块并生成 PDF（只读）');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0; end
        function run(~,ctx)
            file="";
            if isfield(ctx.Options,'File'), file=string(ctx.Options.File); end
            if strlength(file)==0
                [n,p]=uiputfile('*.pdf','保存有效关系');
                if isequal(n,0), return; end
                file=string(fullfile(p,n));
            end
            if ~endsWith(lower(file),".pdf"), file=file+".pdf"; end
            simunanju.analysis.effectiveRelationshipReport(ctx.SystemPath,file);
        end
    end
end
