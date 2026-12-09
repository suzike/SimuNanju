classdef (Abstract) Action < matlab.mixin.Heterogeneous
%ACTION  SimuNanju 动作接口。原地编辑通过 ctx.undoable 提交；副本预览不占用原模型历史。

    methods (Abstract)
        s  = metadata(obj)
        tf = isEnabled(obj, ctx)
        run(obj, ctx)
    end

    methods
        function id = id(obj)
            s = obj.metadata();
            id = s.id;
        end

        function schema = menuItem(obj, ~)
            s = obj.metadata();
            schema = sl_action_schema;
            schema.label = s.labelZH;
            schema.tag = ['SimuNanju_' s.id];
            % R2023b: uiObject 是触发动作的编辑器所显示的图，不是全局 gcs。
            schema.callback = @(cbInfo) dispatchFromMenu(s.id, cbInfo);
            schema.state = 'Enabled';
        end

        function s = spec(obj)
            s = obj.metadata();
        end
    end

    methods (Static, Sealed, Access = protected)
        function obj = getDefaultScalarElement()
            % 异构数组的共同基类是抽象的；默认填充元素必须是具体标量。
            obj = simunanju.actions.ArrangePortBlocks();
        end
    end
end

function dispatchFromMenu(id, cbInfo)
% 只允许实际的 Simulink 图上下文；未知编辑器不能退回另一个窗口的 gcs。
ui = cbInfo.uiObject;
if ~isa(ui, 'Simulink.BlockDiagram') && ~isa(ui, 'Simulink.SubSystem')
    error('simunanju:menu:notDiagram', '请在 Simulink 模型或子系统的编辑器中执行此操作。');
end
simunanju.dispatch(id, ui.Handle);
end
