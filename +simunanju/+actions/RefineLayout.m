classdef RefineLayout < simunanju.actions.AutoLayout
%REFINELAYOUT 在副本中精修走线与局部重叠，不对图层重新排布。
    methods
        function s = metadata(~)
            s = struct('id','refineLayout','labelEN','Refine Layout', ...
                'labelZH','精修布局（保留排布）','category','layout', ...
                'description','直接在当前模型精修走线与局部重叠；保留既有排布，一次撤销可回退。');
        end

        function modes = strategies(~)
            modes = ["refine-routing","refine-overlaps"];
        end
    end
end
