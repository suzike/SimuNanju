classdef AdjustToSources < simunanju.actions.Action
    properties
        Pad (1,1) double = 10
        AllowResize (1,1) logical = true
    end
    methods
        function s=metadata(~)
            s=struct('id','adjustToSources','labelEN','Adjust Blocks to Sources', ...
                'labelZH','按源端口对齐','category','layout', ...
                'description','将所选块的 Y 中心对齐到其输入源端口范围；可伸缩块按范围增高');
        end
        function tf=isEnabled(~,ctx), tf=ctx.hasSelection(); end
        function run(obj,ctx)
            simunanju.ops.alignBlocksToPorts(ctx,ctx.selectedHandles(),"sources", ...
                struct('Pad',obj.Pad,'AllowResize',obj.AllowResize));
        end
    end
end
