classdef MatchBlockSize < simunanju.actions.Action
%MATCHBLOCKSIZE Resize selected blocks so their icon text is fully visible.
    properties
        Padding (1,1) double = 6
        UniformByType (1,1) logical = true
    end
    methods
        function s=metadata(~)
            s=struct('id','matchBlockSize','labelEN','Match Block Size to Icon Text', ...
                'labelZH','按图标文本匹配块尺寸','category','layout', ...
                'description','按块图标文本和字体调整 Constant/Goto/From 等块尺寸，可对同类型块统一尺寸');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0; end
        function run(obj,ctx)
            sel=ctx.selectedHandles();
            answer=inputdlg({'内边距（像素）','同类型统一尺寸（1/0）'}, ...
                '按图标文本匹配块尺寸',[1 40], ...
                {num2str(obj.Padding),num2str(double(obj.UniformByType))});
            if isempty(answer), return; end
            pad=str2double(answer{1}); uniform=logical(str2double(answer{2}));
            if isnan(pad)||pad<0, pad=6; end
            report=simunanju.ops.matchBlockSizeToIconText(ctx,sel, ...
                struct('Padding',pad,'UniformByType',uniform));
            fprintf('按图标文本匹配块尺寸：调整 %d 个块，跳过 %d 个不支持的类型\n', ...
                numel(report.resized),numel(report.skipped));
        end
    end
end
