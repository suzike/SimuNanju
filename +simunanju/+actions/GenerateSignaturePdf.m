classdef GenerateSignaturePdf < simunanju.actions.Action
    methods
        function s=metadata(~)
            s=struct('id','generateSignaturePdf','labelEN','Generate Subsystem Signature', ...
                'labelZH','生成子系统签名 PDF','category','analyze', ...
                'description','为当前子系统列出直接输入/输出端口及信号标签并生成 PDF（只读）');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0; end
        function run(~,ctx)
            file="";
            if isfield(ctx.Options,'File'), file=string(ctx.Options.File); end
            if strlength(file)==0
                [n,p]=uiputfile('*.pdf','保存子系统签名');
                if isequal(n,0), return; end
                file=string(fullfile(p,n));
            end
            if ~endsWith(lower(file),".pdf"), file=file+".pdf"; end
            simunanju.analysis.subsystemSignatureReport(ctx.SystemPath,file);
        end
    end
end
