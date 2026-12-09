classdef ActionStack < handle
%ACTIONSTACK  每个系统独立的 SimuNanju 历史，不接管 Simulink 的原生撤销。
%   push(name, undoFcn, redoFcn) 登记已成功执行的操作，不执行这两个闭包。
%   beginGroup/endGroup 可嵌套；只有最外层非空提交才替换 redo 分支。

    properties (SetAccess = private)
        SystemPath (1,1) string = ""
    end
    properties
        MaxDepth (1,1) double = 100
    end
    properties (Access = private)
        undoStack cell = {}
        redoStack cell = {}
        groupName (1,1) string = ""
        groupBuffer cell = {}
        groupStarts double = []       % 各层开始时已登记的命令数
        abortPending logical = false
        replaying logical = false
    end

    methods (Access = private)
        function obj = ActionStack(sysPath)
            obj.SystemPath = string(sysPath);
        end
    end

    methods (Static)
        function st = of(sysPath)
            key = char(string(sysPath));
            reg = simunanju.undo.ActionStack.registry();
            if isKey(reg,key)
                st=reg(key);
                if currentBinding(st), return; end
            end
            [h,owner]=liveOwner(key);
            owners=ownerTable();
            if owners.Count>reg.Count
                obsolete=setdiff(keys(owners),keys(reg));
                if ~isempty(obsolete),remove(owners,obsolete);end
            end
            st=simunanju.undo.ActionStack(key);
            reg(key)=st;
            owners(key)={h,owner};
        end

        function clearAll()
            reg = simunanju.undo.ActionStack.registry();
            k = reg.keys;
            for i = 1:numel(k)
                reg.remove(k{i});
            end
        end

        function reg = registry()
            persistent m
            if isempty(m)
                m = containers.Map('KeyType', 'char', 'ValueType', 'any');
            end
            reg = m;
        end
    end

    methods
        function push(obj, name, undoFcn, redoFcn)
            arguments
                obj
                name (1,1) string
                undoFcn function_handle
                redoFcn function_handle = @() []
            end
            obj.requireWritable();
            cmd = struct('name', name, 'undo', undoFcn, 'redo', redoFcn);
            if isempty(obj.groupStarts)
                obj.commit(cmd);
            else
                obj.groupBuffer{end+1} = cmd;
            end
        end

        function level = beginGroup(obj, name)
            obj.requireWritable();
            if isempty(obj.groupStarts)
                obj.groupName = string(name);
            end
            obj.groupStarts(end+1) = numel(obj.groupBuffer);
            level = numel(obj.groupStarts);
        end

        function endGroup(obj)
            obj.requireWritable();
            if isempty(obj.groupStarts), return; end
            if numel(obj.groupStarts) == 1
                if ~isempty(obj.groupBuffer)
                    obj.commit(groupCommand(obj.groupName, obj.groupBuffer));
                end
                obj.groupBuffer = {};
                obj.groupName = "";
            end
            obj.groupStarts(end) = [];
        end

        function abortGroup(obj, level)
            % 中止当前组（或从指定 beginGroup 保存点起的全部修改）。
            % 只操作未提交缓冲。如果撤销闭包失败，保留剩余命令供再次 abortGroup。
            if isempty(obj.groupStarts), return; end
            if nargin < 2, level = numel(obj.groupStarts); end
            validateattributes(level, {'numeric'}, {'scalar','integer','>=',1,'<=',numel(obj.groupStarts)});
            guard = obj.replayGuard();
            obj.groupStarts(level+1:end) = [];
            obj.abortPending = true;
            mark = obj.groupStarts(end);
            while numel(obj.groupBuffer) > mark
                cmd = obj.groupBuffer{end};
                cmd.undo();
                obj.groupBuffer(end) = [];
            end
            obj.groupStarts(end) = [];
            if isempty(obj.groupStarts), obj.groupName = ""; end
            obj.abortPending = false;
        end

        function ok = canUndo(obj)
            ok = ~isempty(obj.undoStack) && currentBinding(obj);
        end

        function ok = canRedo(obj)
            ok = ~isempty(obj.redoStack) && currentBinding(obj);
        end

        function name = peekUndoName(obj)
            if obj.canUndo(), name = obj.undoStack{end}.name; else, name = ""; end
        end

        function name = peekRedoName(obj)
            if obj.canRedo(), name = obj.redoStack{end}.name; else, name = ""; end
        end

        function undo(obj)
            obj.requireClosedGroup();
            if ~obj.canUndo(), return; end
            guard = obj.replayGuard();
            cmd = obj.undoStack{end};
            cmd.undo();
            obj.redoStack{end+1} = cmd;
            obj.undoStack(end) = [];
        end

        function redo(obj)
            obj.requireClosedGroup();
            if ~obj.canRedo(), return; end
            guard = obj.replayGuard();
            cmd = obj.redoStack{end};
            cmd.redo();
            obj.undoStack{end+1} = cmd;
            obj.redoStack(end) = [];
        end

        function clear(obj)
            obj.requireIdle();
            obj.undoStack = {};
            obj.redoStack = {};
            obj.groupBuffer = {};
            obj.groupStarts = [];
            obj.groupName = "";
            obj.abortPending = false;
        end

        function d = depth(obj)
            d = numel(obj.undoStack);
        end
    end

    methods (Access = private)
        function commit(obj, cmd)
            % 在丢弃原 redo 之前完成新分支构造（包括深度限制）。
            history = obj.undoStack;
            history{end+1} = cmd;
            if numel(history) > obj.MaxDepth
                history = history(end-obj.MaxDepth+1:end);
            end
            obj.undoStack = history;
            obj.redoStack = {};
        end

        function requireClosedGroup(obj)
            checkBinding(obj);
            if ~isempty(obj.groupStarts)
                error('simunanju:undo:groupOpen', '未提交操作不能借用已提交的撤销/重做历史。');
            end
        end

        function requireWritable(obj)
            obj.requireIdle();
            if obj.abortPending
                error('simunanju:undo:abortPending', '上次回滚未完成，请先重试 abortGroup。');
            end
        end

        function requireIdle(obj)
            if obj.replaying
                error('simunanju:undo:busy', '回放闭包不能重新编辑同一个命令栈。');
            end
        end

        function guard = replayGuard(obj)
            obj.requireIdle();
            guard = onCleanup(@() obj.finishReplay());
            obj.replaying = true;
        end

        function finishReplay(obj)
            obj.replaying = false;
        end
    end
end

function owners = ownerTable()
% Keep per-diagram identity outside the class layout: R2023b may still have
% live instances from an earlier toolbox revision when a menu is refreshed.
persistent table
if ~isa(table,'containers.Map'), table=containers.Map('KeyType','char','ValueType','any'); end
owners=table;
end

function tf = currentBinding(st)
key=char(st.SystemPath); reg=simunanju.undo.ActionStack.registry(); owners=ownerTable();
tf=false;
if ~isKey(reg,key) || ~isKey(owners,key) || ~(reg(key)==st), return; end
bound=owners(key); [h,owner]=liveOwner(key);
tf=isequal(bound{1},h) && isequal(bound{2},owner);
end

function checkBinding(st)
if ~currentBinding(st)
    error('simunanju:undo:staleSystem','原图层已关闭、改名或被替换，不能重放旧编辑。');
end
end

function [h,owner] = liveOwner(key)
% Query only a loaded diagram. Synthetic, non-model keys remain usable for
% standalone commands; inspecting a menu must never load another model.
h=[]; owner=[];
root=strtok(key,'/');
if isempty(root) || ~isvarname(root) || ~bdIsLoaded(root), return; end
try
    h=get_param(key,'Handle'); owner=get_param(h,'Object');
catch
    % The subsystem may have been removed while its root is still loaded.
    h=[]; owner=[];
end
end

function cmd = groupCommand(name, steps)
% 两个闭包共享进度：逆序撤销，正序重做。普通无输出函数也是合法的命令。
applied = numel(steps);
cmd = struct('name', name, 'undo', @() replay(0), 'redo', @() replay(numel(steps)));

    function replay(target)
        before = applied;
        try
            advance(target);
        catch ME
            % 尽可能还原本次回放前的状态；即使补偿也失败，游标仍可供重试。
            try
                advance(before);
            catch restoreError
                ME = addCause(ME, restoreError);
            end
            rethrow(ME);
        end
    end

    function advance(target)
        while applied > target
            step = steps{applied};
            step.undo();
            applied = applied - 1;
        end
        while applied < target
            step = steps{applied+1};
            step.redo();
            applied = applied + 1;
        end
    end
end
