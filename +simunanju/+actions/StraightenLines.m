classdef StraightenLines < simunanju.actions.Action
%STRAIGHTENLINES Align signal neighbours of the selected blocks into one row.
    properties
        Direction (1,1) string = "both"  % forward | backward | both
        Recursive (1,1) logical = false
        MaxDepth (1,1) double = 2
        MaxShift (1,1) double = 200
        Route (1,1) logical = true
    end
    methods
        function s=metadata(~)
            s=struct('id','straightenLines','labelEN','Straighten Lines from Block', ...
                'labelZH','从块拉直线','category','layout', ...
                'description','把所选块的信号邻居沿 Y 对齐到对应端口，碰撞检查并可撤销');
        end
        function tf=isEnabled(~,ctx), tf=ctx.hasSelection(); end
        function run(obj,ctx)
            opts=struct('Direction',obj.Direction,'Recursive',obj.Recursive, ...
                'MaxDepth',obj.MaxDepth,'MaxShift',obj.MaxShift,'Route',obj.Route);
            simunanju.ops.straightenLines(ctx,ctx.selectedHandles(),opts);
        end
    end
end
