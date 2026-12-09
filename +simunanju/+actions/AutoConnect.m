classdef AutoConnect < simunanju.actions.Action
    properties
        IgnoreCase (1,1) logical = false
    end
    methods
        function s=metadata(~)
            s=struct('id','autoConnect','labelEN','Auto Connect', ...
                'labelZH','按端口名自动连线','category','signalRouting', ...
                'description','按端口名匹配子系统/端口块，唯一匹配且未连接时自动连线');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0; end
        function run(obj,ctx)
            simunanju.ops.autoConnect(ctx,struct('IgnoreCase',obj.IgnoreCase));
        end
    end
end
