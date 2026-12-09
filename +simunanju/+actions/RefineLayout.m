classdef RefineLayout < simunanju.actions.AutoLayout
%REFINELAYOUT 在副本中精修走线与局部重叠，不对图层重新排布。
    methods
        function s = metadata(~)
            s = struct('id','refineLayout','labelEN','Refine layout preview (preserve placement)', ...
                'labelZH','精修布局预览（保留排布）','category','layout', ...
                'description','预览走线与局部重叠修整；保留既有排布，不写入原图。');
        end

        function modes = strategies(~)
            modes = ["refine-routing","refine-overlaps"];
        end
    end
end
