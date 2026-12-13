classdef CreateSubsystem < simunanju.actions.Action
%CREATESUBSYSTEM Wrap selected blocks into a new subsystem.
    methods
        function s=metadata(~)
            s=struct('id','createSubsystem','labelEN','Create Subsystem', ...
                'labelZH','创建子系统','category','partition', ...
                'description','把所选块与连线包进新子系统，并按外部信号/端口名命名新端口；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            if isfield(ctx.Options,'Name')
                name=strtrim(string(ctx.Options.Name));
            else
                answer=inputdlg({'新子系统名称：'},'创建子系统',[1 40],{'Subsystem'});
                if isempty(answer), return; end
                name=strtrim(string(answer{1}));
            end
            if strlength(name)==0, name="Subsystem"; end
            r=simunanju.ops.createSubsystemFromBlocks(ctx,ctx.selectedHandles(), ...
                struct('Name',name));
            fprintf('创建子系统：%s（输入端口 %d，输出端口 %d）\n', ...
                r.created,numel(r.inPorts),numel(r.outPorts));
        end
    end
end
