classdef ArrangePortBlocks < simunanju.actions.Action
%ARRANGEPORTBLOCKS  自动排列当前层的 Inport/Outport 块。
%   按端口号对齐并等距排列；有选择时只排列选中的端口块。
%   两侧先计划再共同提交，以便在所有端点归位后恢复信号线的精确几何。

    properties
        Spacing (1,1) double = 30
        Mode (1,1) string = "auto"   % auto | LR | RL | TB | BT
    end

    methods
        function s = metadata(~)
            s = struct( ...
                'id',          'arrangePortBlocks', ...
                'labelEN',     'Arrange Port Blocks', ...
                'labelZH',     '排列端口块', ...
                'category',    'layout', ...
                'description', '按端口号排序并对齐当前子系统的输入/输出端口块');
        end

        function tf = isEnabled(~, ctx)
            tf = ~isempty(ctx.SystemPath) && strlength(ctx.SystemPath) > 0;
        end

        function run(obj, ctx)
            ctx.undoable("排列端口块", @() obj.arrangePorts(ctx));
        end
    end

    methods (Access = private)
        function arrangePorts(obj, ctx)
            sys = char(ctx.SystemPath);
            sel = ctx.selectedHandles();
            ins = obj.replayable(sys, portBlocks('Inport'));
            outs = obj.replayable(sys, portBlocks('Outport'));
            [ins, inPos] = obj.planSide(ins, true);
            [outs, outPos] = obj.planSide(outs, false);
            simunanju.ops.movePortBlocksExact(ctx, [ins; outs], [inPos; outPos]);

            function h = portBlocks(kind)
                h = find_system(sys, 'SearchDepth', 1, 'FindAll', 'on', ...
                    'LookUnderMasks', 'all', 'FollowLinks', 'on', 'Type', 'block', ...
                    'Parent', sys, 'BlockType', kind);
                h = h(:);
                if ~isempty(sel), h = h(ismember(h, sel)); end
            end
        end

        function h = replayable(~, sys, h)
            % Include complete in-layer fans. An unreplayable pin must not
            % prevent independent ports from being arranged.
            keep = false(numel(h), 1);
            for k = 1:numel(h)
                try
                    simunanju.ops.readPortMoveGeometry(sys, h(k));
                    keep(k) = true;
                catch err
                    if ~startsWith(err.identifier,'simunanju:portMove:Unsupported'),rethrow(err);end
                end
            end
            if any(~keep)
                fprintf('[SimuNanju] %d 个端口的针脚或线树不能精确回放，保持原位。\n', nnz(~keep));
            end
            h = h(keep);
        end

        function [h, target] = planSide(obj, h, isInput)
            pos = zeros(numel(h), 4);
            target = pos;
            if isempty(h), return; end
            pnum = zeros(numel(h), 1);
            for k = 1:numel(h)
                pnum(k) = str2double(get_param(h(k), 'Port'));
                pos(k,:) = get_param(h(k), 'Position');
            end
            [~, ord] = sort(pnum);
            h = h(ord); pos = pos(ord,:); target = pos;
            widths = pos(:,3) - pos(:,1); heights = pos(:,4) - pos(:,2);
            switch obj.Mode
                case {"auto", "LR", "RL"}
                    if isInput, x = min(pos(:,1)); else, x = max(pos(:,1)); end
                    total = sum(heights) + obj.Spacing * (numel(h)-1);
                    y = (min(pos(:,2)) + max(pos(:,4))) / 2 - total/2;
                    for k = 1:numel(h)
                        target(k,:) = [x, round(y), x + widths(k), round(y) + heights(k)];
                        y = y + heights(k) + obj.Spacing;
                    end
                case {"TB", "BT"}
                    y = min(pos(:,2));
                    total = sum(widths) + obj.Spacing * (numel(h)-1);
                    x = mean((pos(:,1) + pos(:,3))/2) - total/2;
                    for k = 1:numel(h)
                        target(k,:) = [round(x), y, round(x) + widths(k), y + heights(k)];
                        x = x + widths(k) + obj.Spacing;
                    end
            end
        end
    end
end
