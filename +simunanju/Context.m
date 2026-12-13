classdef Context < handle
%CONTEXT  Action 的系统、选择、选项和事务边界。

    properties (SetAccess = private)
        SystemPath (1,1) string
        Selection cell = {}          % 选中块的句柄或路径
    end
    properties
        SelectedLines double = []    % 选中线的句柄
    end
    properties
        Options struct = struct()
        DryRun (1,1) logical = false % 跳过写事务，不以先写后撤销模拟预览
    end
    properties (Access = private)
        Stack
    end

    methods (Static)
        function [selection, lines] = diagramSelection(sys)
            % 菜单和执行时读取同一图层；仅查看菜单不创建 Context 和撤销栈。
            % SearchDepth=1 仍可能包含父图中选中的子系统自身，故限制 Parent。
            h = find_system(sys, 'SearchDepth', 1, 'FindAll', 'on', ...
                'LookUnderMasks', 'all', 'FollowLinks', 'on', 'Type', 'block', ...
                'Parent', sys, 'Selected', 'on');
            selection = num2cell(h);
            lines = find_system(sys, 'SearchDepth', 1, 'FindAll', 'on', ...
                'FollowLinks', 'off', 'Type', 'line', 'Selected', 'on');
            lines = double(lines(:));
        end
    end

    methods
        function obj = Context(sysPath, selection)
            arguments
                sysPath
                selection cell = {}
            end
            if isnumeric(sysPath), sysPath = getfullname(sysPath); end
            obj.SystemPath = string(sysPath);
            obj.Selection = selection;
            obj.Stack = simunanju.undo.ActionStack.of(char(obj.SystemPath));
        end

        function st = undoStack(obj)
            obj.requireLiveHistory();
            st = obj.Stack;
        end

        function tf = hasSelection(obj)
            tf = ~isempty(obj.Selection);
        end

        function h = selectedHandles(obj)
            h = zeros(1, numel(obj.Selection));
            for k = 1:numel(obj.Selection)
                s = obj.Selection{k};
                if isnumeric(s)
                    h(k) = double(s);
                else
                    h(k) = get_param(char(s), 'Handle');
                end
            end
        end

        function undoable(obj, name, fcn)
            % 原地编辑全部放在 fcn 内；DryRun 不调用 fcn，也不动历史。
            if obj.DryRun, return; end
            level = obj.Stack.beginGroup(name);
            try
                fcn();
                obj.Stack.endGroup();
            catch ME
                try
                    obj.Stack.abortGroup(level);
                catch rollbackError
                    ME = addCause(ME, rollbackError);
                end
                rethrow(ME);
            end
        end

        function push(obj, name, undoFcn, redoFcn)
            arguments
                obj
                name (1,1) string
                undoFcn function_handle
                redoFcn function_handle = @() []
            end
            obj.requireLiveHistory();
            obj.Stack.push(name, undoFcn, redoFcn);
        end
    end

    methods (Access = private)
        function requireLiveHistory(obj)
            if obj.DryRun
                error('simunanju:context:dryRun', 'DryRun 不提供可写撤销栈，也不登记历史。');
            end
        end
    end
end
