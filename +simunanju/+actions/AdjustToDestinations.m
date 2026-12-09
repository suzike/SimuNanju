classdef AdjustToDestinations < simunanju.actions.Action
    properties
        Pad (1,1) double = 10
        AllowResize (1,1) logical = true
    end
    methods
        function s=metadata(~)
            s=struct('id','adjustToDestinations','labelEN','Adjust Blocks to Destinations', ...
                'labelZH','按目标端口对齐','category','layout', ...
                'description','将所选块的 Y 中心对齐到其输出目标端口范围；可伸缩块按范围增高');
        end
        function tf=isEnabled(~,ctx), tf=ctx.hasSelection(); end
        function run(obj,ctx)
            simunanju.ops.alignBlocksToPorts(ctx,ctx.selectedHandles(),"destinations", ...
                struct('Pad',obj.Pad,'AllowResize',obj.AllowResize));
        end
    end
end
