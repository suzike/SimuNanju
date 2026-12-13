classdef CreateBus < simunanju.actions.Action
%CREATEBUS Combine selected source signals into a bus with selectors for destinations.
    methods
        function s=metadata(~)
            s=struct('id','createBus','labelEN','Create Bus', ...
                'labelZH','创建总线','category','bus', ...
                'description','把所选源块的输出汇成 Bus Creator，并为原有目的地插入 Bus Selector；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            if isfield(ctx.Options,'Name')
                name=strtrim(string(ctx.Options.Name));
            else
                answer=inputdlg({'总线名称前缀：'},'创建总线',[1 40],{'Bus'});
                if isempty(answer), return; end
                name=strtrim(string(answer{1}));
            end
            if strlength(name)==0, name="Bus"; end
            r=simunanju.ops.createBusFromSignals(ctx,ctx.selectedHandles(), ...
                struct('Name',name));
            fprintf('创建总线：%s（%d 个元素，重接 %d 个目的地）\n', ...
                r.creator,numel(r.elements),r.destinations);
        end
    end
end
